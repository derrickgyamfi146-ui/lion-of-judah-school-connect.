export type SchoolMemberRole = "teacher" | "guardian" | "staff";

export interface ProvisionSchoolMemberInput {
  schoolId: string;
  displayName: string;
  firebaseUid: string;
  role: SchoolMemberRole;
  authorizedAdminFirebaseUid: string;
  operatorReference: string;
  staffNumber?: string;
}

export interface ProvisionSchoolMemberResult {
  schoolId: string;
  userId: string;
  membershipId: string;
  role: SchoolMemberRole;
  staffProfileCreated: boolean;
  alreadyProvisioned: boolean;
}

export interface ProvisionDatabase {
  query(
    statement: string,
    values?: unknown[],
  ): Promise<{ rows: Record<string, unknown>[] }>;
}

function boundedText(value: string, field: string, minimum: number, maximum: number): string {
  const normalized = value.trim();
  if (
    normalized.length < minimum ||
    normalized.length > maximum ||
    /[\u0000-\u001f\u007f]/.test(normalized)
  ) {
    throw new TypeError(`${field} must contain ${minimum} to ${maximum} valid characters.`);
  }
  return normalized;
}

export function validateProvisionSchoolMemberInput(
  input: ProvisionSchoolMemberInput,
): ProvisionSchoolMemberInput {
  const schoolId = boundedText(input.schoolId, "School ID", 36, 36).toLowerCase();
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(schoolId)) {
    throw new TypeError("School ID must be a valid UUID.");
  }
  if (!["teacher", "guardian", "staff"].includes(input.role)) {
    throw new TypeError("Only teacher, guardian, or staff memberships may be provisioned by this command.");
  }

  const displayName = boundedText(input.displayName, "Display name", 1, 160);
  const firebaseUid = boundedText(input.firebaseUid, "Firebase UID", 1, 128);
  const authorizedAdminFirebaseUid = boundedText(
    input.authorizedAdminFirebaseUid,
    "Authorizing administrator Firebase UID",
    1,
    128,
  );
  const operatorReference = boundedText(input.operatorReference, "Operator reference", 2, 160);

  let staffNumber: string | undefined;
  if (input.role === "teacher" || input.role === "staff") {
    if (input.staffNumber === undefined) {
      throw new TypeError("A school-issued staff number is required for teacher and staff accounts.");
    }
    staffNumber = boundedText(input.staffNumber, "Staff number", 1, 40);
  } else if (input.staffNumber !== undefined && input.staffNumber.trim() !== "") {
    throw new TypeError("Guardian accounts must not be assigned a staff number.");
  }

  if (firebaseUid === authorizedAdminFirebaseUid) {
    throw new TypeError("The target account and authorizing administrator must be different accounts.");
  }

  return {
    schoolId,
    displayName,
    firebaseUid,
    role: input.role,
    authorizedAdminFirebaseUid,
    operatorReference,
    ...(staffNumber === undefined ? {} : { staffNumber }),
  };
}

function isTrue(value: unknown): boolean {
  return value === true || value === "t";
}

/**
 * Adds a pre-created Firebase identity to an active school using a trusted
 * operator connection. An active school administrator must authorize it.
 *
 * This cannot create school_admin memberships, change existing roles,
 * reactivate disabled accounts, verify guardian relationships, or assign
 * teachers to classes. Those actions need separate reviewed workflows.
 */
export async function provisionSchoolMember(
  db: ProvisionDatabase,
  untrustedInput: ProvisionSchoolMemberInput,
): Promise<ProvisionSchoolMemberResult> {
  const input = validateProvisionSchoolMemberInput(untrustedInput);

  await db.query("BEGIN");
  try {
    await db.query("SET LOCAL lock_timeout = '10s'");
    await db.query(
      "SELECT pg_advisory_xact_lock(hashtext($1), hashtext($2))",
      ["lion_of_judah_school_member_provisioning", `${input.schoolId}:${input.firebaseUid}`],
    );

    const roleResult = await db.query(
      `SELECT current_user AS role_name,
              pg_has_role(current_user, 'school_app_api', 'MEMBER') AS is_runtime_api_role,
              (
                SELECT count(*) = 5 AND bool_and(c.relowner = (
                  SELECT oid FROM pg_roles WHERE rolname = current_user
                ))
                  FROM pg_class c
                  JOIN pg_namespace n ON n.oid = c.relnamespace
                 WHERE n.nspname = 'public'
                   AND c.relkind IN ('r','p')
                   AND c.relname = ANY($1::text[])
              ) AS owns_provisioning_tables`,
      [["schools", "user_accounts", "school_memberships", "staff_profiles", "audit_events"]],
    );
    const role = roleResult.rows[0];
    if (!role || isTrue(role.is_runtime_api_role)) {
      throw new Error("Refusing to provision memberships with the app's runtime database role.");
    }
    if (!isTrue(role.owns_provisioning_tables)) {
      throw new Error(
        "The database connection must be the trusted owner of the school, account, membership, staff-profile, and audit tables.",
      );
    }

    const authorizerResult = await db.query(
      `SELECT s.id::text AS school_id,
              ua.id::text AS actor_user_id,
              sm.id::text AS actor_membership_id
         FROM public.schools s
         JOIN public.school_memberships sm ON sm.school_id = s.id
         JOIN public.user_accounts ua ON ua.id = sm.user_id
        WHERE s.id = $1::uuid
          AND s.status = 'active'
          AND ua.identity_subject = $2
          AND ua.account_active = true
          AND sm.role = 'school_admin'
          AND sm.status = 'active'
        FOR UPDATE OF s, ua, sm`,
      [input.schoolId, input.authorizedAdminFirebaseUid],
    );
    const authorizer = authorizerResult.rows[0];
    if (!authorizer) {
      throw new Error(
        "Provisioning requires an active school and an active school administrator who explicitly authorized this account.",
      );
    }

    const existingUserResult = await db.query(
      `SELECT id::text AS id, display_name, account_active
         FROM public.user_accounts
        WHERE identity_subject = $1
        FOR UPDATE`,
      [input.firebaseUid],
    );

    let userId: string;
    const existingUser = existingUserResult.rows[0];
    if (existingUser) {
      if (!isTrue(existingUser.account_active)) {
        throw new Error("The Firebase identity is mapped to a disabled account. A separate review is required.");
      }
      if (String(existingUser.display_name) !== input.displayName) {
        throw new Error(
          "The Firebase identity is already mapped to a different display name. No account details were changed.",
        );
      }
      userId = String(existingUser.id);
    } else {
      const userResult = await db.query(
        `INSERT INTO public.user_accounts (identity_subject, display_name, account_active)
         VALUES ($1, $2, true)
         RETURNING id::text AS id`,
        [input.firebaseUid, input.displayName],
      );
      const newUserId = userResult.rows[0]?.id;
      if (typeof newUserId !== "string" || newUserId.length === 0) {
        throw new Error("The database did not return the new user account ID.");
      }
      userId = newUserId;
    }

    const membershipResult = await db.query(
      `SELECT id::text AS id, role, status
         FROM public.school_memberships
        WHERE school_id = $1::uuid AND user_id = $2::uuid
        FOR UPDATE`,
      [input.schoolId, userId],
    );
    const existingMembership = membershipResult.rows[0];

    if (existingMembership) {
      if (existingMembership.role !== input.role || existingMembership.status !== "active") {
        throw new Error(
          "This account already has a different, suspended, or revoked school membership. No role or status was changed.",
        );
      }
      if (input.role === "teacher" || input.role === "staff") {
        const profileResult = await db.query(
          `SELECT staff_number
             FROM public.staff_profiles
            WHERE school_id = $1::uuid AND user_id = $2::uuid
            FOR UPDATE`,
          [input.schoolId, userId],
        );
        if (profileResult.rows[0]?.staff_number !== input.staffNumber) {
          throw new Error("This membership already exists but its staff profile does not match. Manual review is required.");
        }
      }
      await db.query("COMMIT");
      return {
        schoolId: input.schoolId,
        userId,
        membershipId: String(existingMembership.id),
        role: input.role,
        staffProfileCreated: false,
        alreadyProvisioned: true,
      };
    }

    const newMembershipResult = await db.query(
      `INSERT INTO public.school_memberships (school_id, user_id, role, status)
       VALUES ($1::uuid, $2::uuid, $3, 'active')
       RETURNING id::text AS id`,
      [input.schoolId, userId, input.role],
    );
    const membershipId = newMembershipResult.rows[0]?.id;
    if (typeof membershipId !== "string" || membershipId.length === 0) {
      throw new Error("The database did not return the new school membership ID.");
    }

    const staffProfileCreated = input.role === "teacher" || input.role === "staff";
    if (staffProfileCreated) {
      await db.query(
        `INSERT INTO public.staff_profiles (school_id, user_id, staff_number, employment_status)
         VALUES ($1::uuid, $2::uuid, $3, 'active')`,
        [input.schoolId, userId, input.staffNumber],
      );
    }

    await db.query(
      `INSERT INTO public.audit_events
         (school_id, actor_user_id, action, entity_type, entity_id, details)
       VALUES ($1::uuid, $2::uuid, 'school_member_provisioned',
               'school_membership', $3::uuid, $4::jsonb)`,
      [
        input.schoolId,
        String(authorizer.actor_user_id),
        membershipId,
        JSON.stringify({
          provisioning_method: "trusted_operator_cli",
          operator_reference: input.operatorReference,
          role: input.role,
          authorized_by_membership_id: String(authorizer.actor_membership_id),
          staff_profile_created: staffProfileCreated,
        }),
      ],
    );

    await db.query("COMMIT");
    return {
      schoolId: input.schoolId,
      userId,
      membershipId,
      role: input.role,
      staffProfileCreated,
      alreadyProvisioned: false,
    };
  } catch (error) {
    try {
      await db.query("ROLLBACK");
    } catch {
      // Preserve the original provisioning error.
    }
    throw error;
  }
}
