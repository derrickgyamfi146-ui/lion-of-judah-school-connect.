const fs = require('node:fs');
const path = require('node:path');
const { initializeTestEnvironment, assertFails, assertSucceeds } = require('@firebase/rules-unit-testing');
const { doc, getDoc, setDoc, updateDoc, serverTimestamp, collection, getDocs, query, where } = require('firebase/firestore');

const PROJECT_ID = 'lion-of-judah-firestore-rules-test';
let testEnv;

const schoolDoc = (db, suffix) => doc(db, 'schools/demo-school', suffix);
const studentDoc = (db, id) => doc(db, 'schools/demo-school/students', id);
const attendanceDoc = (db, id) => doc(db, 'schools/demo-school/attendance', id);

describe('Firestore Spark rules - isolated synthetic data', function () {
  before(async function () {
    testEnv = await initializeTestEnvironment({
      projectId: PROJECT_ID,
      firestore: { rules: fs.readFileSync(path.join(__dirname, 'firestore.rules'), 'utf8') }
    });
  });

  beforeEach(async function () {
    await testEnv.clearFirestore();
    await testEnv.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();
      await setDoc(doc(db, 'schools/demo-school'), { name: 'Synthetic School' });
      await setDoc(schoolDoc(db, 'members/admin-1'), { uid: 'admin-1', role: 'school_admin', status: 'active', displayName: 'Synthetic Admin', createdAt: new Date() });
      await setDoc(schoolDoc(db, 'members/teacher-1'), { uid: 'teacher-1', role: 'teacher', status: 'active', displayName: 'Synthetic Teacher', createdAt: new Date() });
      await setDoc(schoolDoc(db, 'members/guardian-1'), { uid: 'guardian-1', role: 'guardian', status: 'active', displayName: 'Synthetic Guardian One', createdAt: new Date() });
      await setDoc(schoolDoc(db, 'members/guardian-2'), { uid: 'guardian-2', role: 'guardian', status: 'active', displayName: 'Synthetic Guardian Two', createdAt: new Date() });
      await setDoc(schoolDoc(db, 'classes/class-1'), { assignedTeacherUids: ['teacher-1'] });
      await setDoc(schoolDoc(db, 'assignments/teacher-1_class-1_subject-1'), {
        teacherUid: 'teacher-1', classId: 'class-1', subjectId: 'subject-1', status: 'active'
      });
      await setDoc(schoolDoc(db, 'guardianLinks/student-1_guardian-1'), {
        studentId: 'student-1', guardianUid: 'guardian-1', status: 'verified'
      });
      await setDoc(schoolDoc(db, 'guardianLinks/student-2_guardian-2'), {
        studentId: 'student-2', guardianUid: 'guardian-2', status: 'verified'
      });
      await setDoc(studentDoc(db, 'student-1'), { displayName: 'Synthetic Student One', classId: 'class-1', studentStatus: 'active' });
      await setDoc(studentDoc(db, 'student-2'), { displayName: 'Synthetic Student Two', classId: 'class-2', studentStatus: 'active' });
      await setDoc(attendanceDoc(db, 'att-1'), {
        studentId: 'student-1', classId: 'class-1', subjectId: 'subject-1',
        date: '2026-12-01', status: 'present', operationId: 'op-1', createdBy: 'teacher-1'
      });
    });
  });

  after(async function () { await testEnv.cleanup(); });

  it('denies unauthenticated school and student reads', async function () {
    const db = testEnv.unauthenticatedContext().firestore();
    await assertFails(getDoc(doc(db, 'schools/demo-school')));
    await assertFails(getDoc(studentDoc(db, 'student-1')));
  });

  it('allows an active admin to read the school and create a student', async function () {
    const db = testEnv.authenticatedContext('admin-1').firestore();
    await assertSucceeds(getDoc(doc(db, 'schools/demo-school')));
    await assertSucceeds(setDoc(studentDoc(db, 'student-3'), { displayName: 'Synthetic Student Three', classId: 'class-1', studentStatus: 'active' }));
  });

  it('rejects private identity and contact fields in the shared student directory', async function () {
    const db = testEnv.authenticatedContext('admin-1').firestore();
    await assertFails(setDoc(studentDoc(db, 'student-private-leak'), {
      displayName: 'Synthetic Student', classId: 'class-1', studentStatus: 'active',
      guardianPhone: '+233000000000'
    }));
  });

  it('allows only administrators to read private student details', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(doc(context.firestore(), 'schools/demo-school/studentPrivate/student-1'), {
        legalName: 'Synthetic Legal Name', guardianPhone: '+233000000000'
      });
    });
    const guardianDb = testEnv.authenticatedContext('guardian-1').firestore();
    const teacherDb = testEnv.authenticatedContext('teacher-1').firestore();
    const adminDb = testEnv.authenticatedContext('admin-1').firestore();
    const privateDoc = (db) => doc(db, 'schools/demo-school/studentPrivate/student-1');
    await assertFails(getDoc(privateDoc(guardianDb)));
    await assertFails(getDoc(privateDoc(teacherDb)));
    await assertSucceeds(getDoc(privateDoc(adminDb)));
  });

  it('denies a guardian access to another guardian child', async function () {
    const db = testEnv.authenticatedContext('guardian-1').firestore();
    await assertSucceeds(getDoc(studentDoc(db, 'student-1')));
    await assertFails(getDoc(studentDoc(db, 'student-2')));
  });

  it('denies access to a different school namespace without membership', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(doc(context.firestore(), 'schools/other-school/students/secret'), {
        displayName: 'Other School Student', classId: 'class-1'
      });
    });
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    await assertFails(getDoc(doc(db, 'schools/other-school/students/secret')));
  });

  it('denies unfiltered teacher roster queries but permits the assigned-class query', async function () {
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    await assertFails(getDocs(collection(db, 'schools/demo-school/students')));
    const assignedClassQuery = query(
      collection(db, 'schools/demo-school/students'),
      where('classId', '==', 'class-1')
    );
    await assertSucceeds(getDocs(assignedClassQuery));
  });

  it('denies a suspended guardian reading their former guardian-link document', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(schoolDoc(context.firestore(), 'members/guardian-1'), {
        uid: 'guardian-1', role: 'guardian', status: 'suspended'
      });
    });
    const db = testEnv.authenticatedContext('guardian-1').firestore();
    await assertFails(getDoc(schoolDoc(db, 'guardianLinks/student-1_guardian-1')));
  });

  it('denies a guardian creating or verifying their own link', async function () {
    const db = testEnv.authenticatedContext('guardian-1').firestore();
    await assertFails(setDoc(schoolDoc(db, 'guardianLinks/student-3_guardian-1'), {
      studentId: 'student-3', guardianUid: 'guardian-1', status: 'verified'
    }));
  });

  it('allows an assigned teacher to read assigned attendance', async function () {
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    await assertSucceeds(getDoc(attendanceDoc(db, 'att-1')));
  });

  it('allows an assigned teacher to submit attendance with an idempotency document ID', async function () {
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    await assertSucceeds(setDoc(attendanceDoc(db, 'op-good'), {
      studentId: 'student-1', classId: 'class-1', subjectId: 'subject-1',
      date: '2026-12-01', status: 'present', operationId: 'op-good', createdBy: 'teacher-1'
    }));
  });

  it('denies a teacher using their assignment to write attendance for a different class student', async function () {
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    await assertFails(setDoc(attendanceDoc(db, 'op-cross-class'), {
      studentId: 'student-2', classId: 'class-1', subjectId: 'subject-1',
      date: '2026-12-01', status: 'present', operationId: 'op-cross-class', createdBy: 'teacher-1'
    }));
  });

  it('denies a teacher writing attendance for an unassigned class', async function () {
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    await assertFails(setDoc(attendanceDoc(db, 'att-2'), {
      studentId: 'student-2', classId: 'class-2', subjectId: 'subject-2',
      date: '2026-12-01', status: 'present', operationId: 'op-2', createdBy: 'teacher-1'
    }));
  });

  it('denies attendance and result writes for inactive or archived students', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();
      await setDoc(studentDoc(db, 'student-1'), {
        displayName: 'Synthetic Student One',
        classId: 'class-1',
        studentStatus: 'inactive'
      });
      await setDoc(studentDoc(db, 'student-archived'), {
        displayName: 'Synthetic Archived Student',
        classId: 'class-1',
        studentStatus: 'archived'
      });
    });
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    await assertFails(setDoc(attendanceDoc(db, 'op-inactive-student'), {
      studentId: 'student-1', classId: 'class-1', subjectId: 'subject-1',
      date: '2026-12-01', status: 'present',
      operationId: 'op-inactive-student', createdBy: 'teacher-1'
    }));
    await assertFails(setDoc(doc(db, 'schools/demo-school/results/result-archived-student'), {
      studentId: 'student-archived', classId: 'class-1', subjectId: 'subject-1',
      status: 'draft', createdBy: 'teacher-1'
    }));
  });

  it('denies a guardian reading a pending child link target', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(schoolDoc(context.firestore(), 'guardianLinks/student-3_guardian-1'), {
        studentId: 'student-3', guardianUid: 'guardian-1', status: 'pending'
      });
      await setDoc(studentDoc(context.firestore(), 'student-3'), { displayName: 'Pending Student', classId: 'class-1' });
    });
    const db = testEnv.authenticatedContext('guardian-1').firestore();
    await assertFails(getDoc(studentDoc(db, 'student-3')));
  });

  it('denies a teacher creating a result for a student outside the assigned class', async function () {
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    await assertFails(setDoc(doc(db, 'schools/demo-school/results/result-cross-class'), {
      studentId: 'student-2', classId: 'class-1', subjectId: 'subject-1',
      status: 'draft', createdBy: 'teacher-1'
    }));
  });

  it('allows a teacher to create only a draft result for an assigned student', async function () {
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    const resultRef = doc(db, 'schools/demo-school/results/result-draft');
    await assertSucceeds(setDoc(resultRef, {
      studentId: 'student-1', classId: 'class-1', subjectId: 'subject-1',
      status: 'draft', createdBy: 'teacher-1'
    }));
    await assertFails(setDoc(resultRef, {
      studentId: 'student-1', classId: 'class-1', subjectId: 'subject-1',
      status: 'published', createdBy: 'teacher-1'
    }));
  });

  it('denies a teacher changing their own membership role', async function () {
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    await assertFails(setDoc(schoolDoc(db, 'members/teacher-1'), {
      uid: 'teacher-1', role: 'school_admin', status: 'active'
    }));
  });

  it('denies an administrator changing their own membership role', async function () {
    const db = testEnv.authenticatedContext('admin-1').firestore();
    await assertFails(setDoc(schoolDoc(db, 'members/admin-1'), {
      uid: 'admin-1', role: 'teacher', status: 'active'
    }));
  });

  it('allows a guardian to read published results but not draft results', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();
      await setDoc(doc(db, 'schools/demo-school/results/published-result'), {
        studentId: 'student-1', classId: 'class-1', subjectId: 'subject-1', status: 'published'
      });
      await setDoc(doc(db, 'schools/demo-school/results/draft-result'), {
        studentId: 'student-1', classId: 'class-1', subjectId: 'subject-1', status: 'draft'
      });
    });
    const db = testEnv.authenticatedContext('guardian-1').firestore();
    await assertSucceeds(getDoc(doc(db, 'schools/demo-school/results/published-result')));
    await assertFails(getDoc(doc(db, 'schools/demo-school/results/draft-result')));
  });

  it('denies a suspended teacher reading their former assignment', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(schoolDoc(context.firestore(), 'members/teacher-1'), {
        uid: 'teacher-1', role: 'teacher', status: 'suspended'
      });
    });
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    await assertFails(getDoc(schoolDoc(db, 'assignments/teacher-1_class-1_subject-1')));
  });

  it('denies a teacher reading fee invoices', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(doc(context.firestore(), 'schools/demo-school/invoices/invoice-1'), {
        studentId: 'student-1', balancePesewas: 1000
      });
    });
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    await assertFails(getDoc(doc(db, 'schools/demo-school/invoices/invoice-1')));
  });

  it('denies all client-side payment posting in this spike', async function () {
    const db = testEnv.authenticatedContext('admin-1').firestore();
    await assertFails(setDoc(doc(db, 'schools/demo-school/payments', 'payment-1'), {
      studentId: 'student-1', amountPesewas: 1000
    }));
  });


  it('denies an administrator from creating a second administrator directly', async function () {
    const db = testEnv.authenticatedContext('admin-1').firestore();
    await assertFails(setDoc(schoolDoc(db, 'members/admin-2'), {
      uid: 'admin-2', role: 'school_admin', status: 'active'
    }));
  });

  it('denies an administrator from promoting a non-admin member to school administrator', async function () {
    const db = testEnv.authenticatedContext('admin-1').firestore();
    await assertFails(setDoc(schoolDoc(db, 'members/teacher-1'), {
      uid: 'teacher-1', role: 'school_admin', status: 'active'
    }));
  });

  it('denies a teacher from creating a school membership', async function () {
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    await assertFails(setDoc(schoolDoc(db, 'members/teacher-2'), {
      uid: 'teacher-2', role: 'teacher', status: 'active'
    }));
  });


  it('denies a guardian reading another guardian link document', async function () {
    const db = testEnv.authenticatedContext('guardian-1').firestore();
    await assertFails(getDoc(schoolDoc(db, 'guardianLinks/student-2_guardian-2')));
  });

  it('denies a teacher reading another teacher assignment document', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(schoolDoc(context.firestore(), 'members/teacher-2'), {
        uid: 'teacher-2', role: 'teacher', status: 'active'
      });
      await setDoc(schoolDoc(context.firestore(), 'assignments/teacher-2_class-2_subject-2'), {
        teacherUid: 'teacher-2', classId: 'class-2', subjectId: 'subject-2', status: 'active'
      });
    });
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    await assertFails(getDoc(schoolDoc(db, 'assignments/teacher-2_class-2_subject-2')));
  });

  it('denies a teacher publishing or editing a draft result', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(doc(context.firestore(), 'schools/demo-school/results/teacher-draft'), {
        studentId: 'student-1', classId: 'class-1', subjectId: 'subject-1',
        status: 'draft', createdBy: 'teacher-1'
      });
    });
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    await assertFails(setDoc(doc(db, 'schools/demo-school/results/teacher-draft'), {
      studentId: 'student-1', classId: 'class-1', subjectId: 'subject-1',
      status: 'published', createdBy: 'teacher-1'
    }));
  });


  it('allows teachers to read only subjects explicitly assigned to them', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();
      await setDoc(schoolDoc(db, 'subjects/subject-1'), {
        name: 'Synthetic Mathematics', assignedTeacherUids: ['teacher-1']
      });
      await setDoc(schoolDoc(db, 'subjects/subject-2'), {
        name: 'Synthetic Science', assignedTeacherUids: ['teacher-2']
      });
    });
    const teacherDb = testEnv.authenticatedContext('teacher-1').firestore();
    await assertSucceeds(getDoc(schoolDoc(teacherDb, 'subjects/subject-1')));
    await assertFails(getDoc(schoolDoc(teacherDb, 'subjects/subject-2')));
    const guardianDb = testEnv.authenticatedContext('guardian-1').firestore();
    await assertFails(getDoc(schoolDoc(guardianDb, 'subjects/subject-1')));
  });

  it('denies a teacher reading a student in a class they are not assigned to', async function () {
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    await assertFails(getDoc(studentDoc(db, 'student-2')));
  });

  it('allows a guardian to read only their verified child invoice', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();
      await setDoc(doc(db, 'schools/demo-school/invoices/invoice-child-1'), {
        studentId: 'student-1', balancePesewas: 12000
      });
      await setDoc(doc(db, 'schools/demo-school/invoices/invoice-child-2'), {
        studentId: 'student-2', balancePesewas: 8000
      });
    });
    const db = testEnv.authenticatedContext('guardian-1').firestore();
    await assertSucceeds(getDoc(doc(db, 'schools/demo-school/invoices/invoice-child-1')));
    await assertFails(getDoc(doc(db, 'schools/demo-school/invoices/invoice-child-2')));
  });

  it('denies school-data reads after an administrator membership is suspended', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(schoolDoc(context.firestore(), 'members/admin-1'), {
        uid: 'admin-1', role: 'school_admin', status: 'suspended'
      });
    });
    const db = testEnv.authenticatedContext('admin-1').firestore();
    await assertFails(getDoc(doc(db, 'schools/demo-school')));
    await assertFails(getDoc(studentDoc(db, 'student-1')));
  });


  it('denies teachers from creating or editing student master records', async function () {
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    await assertFails(setDoc(studentDoc(db, 'student-new'), {
      displayName: 'Unauthorized Student', classId: 'class-1'
    }));
    await assertFails(setDoc(studentDoc(db, 'student-1'), {
      displayName: 'Changed Student Name', classId: 'class-1'
    }));
  });

  it('denies guardians from changing student or invoice records', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(doc(context.firestore(), 'schools/demo-school/invoices/invoice-child-1'), {
        studentId: 'student-1', balancePesewas: 12000
      });
    });
    const db = testEnv.authenticatedContext('guardian-1').firestore();
    await assertFails(setDoc(studentDoc(db, 'student-1'), {
      displayName: 'Tampered Student', classId: 'class-1'
    }));
    await assertFails(setDoc(doc(db, 'schools/demo-school/invoices/invoice-child-1'), {
      studentId: 'student-1', balancePesewas: 0
    }));
  });

  it('denies guardians from submitting attendance or creating results', async function () {
    const db = testEnv.authenticatedContext('guardian-1').firestore();
    await assertFails(setDoc(attendanceDoc(db, 'guardian-attendance'), {
      studentId: 'student-1', classId: 'class-1', subjectId: 'subject-1',
      date: '2026-12-01', status: 'present',
      operationId: 'guardian-attendance', createdBy: 'guardian-1'
    }));
    await assertFails(setDoc(doc(db, 'schools/demo-school/results/guardian-result'), {
      studentId: 'student-1', classId: 'class-1', subjectId: 'subject-1',
      status: 'draft', createdBy: 'guardian-1'
    }));
  });

  it('keeps audit event writes blocked until a trusted audit design exists', async function () {
    const adminDb = testEnv.authenticatedContext('admin-1').firestore();
    const teacherDb = testEnv.authenticatedContext('teacher-1').firestore();
    await assertFails(setDoc(doc(adminDb, 'schools/demo-school/auditEvents/fake-admin-event'), {
      actorUid: 'admin-1', action: 'student.updated'
    }));
    await assertFails(setDoc(doc(teacherDb, 'schools/demo-school/auditEvents/fake-teacher-event'), {
      actorUid: 'teacher-1', action: 'attendance.created'
    }));
  });


  it('denies a signed-in outsider from self-provisioning or reading school data', async function () {
    const db = testEnv.authenticatedContext('unapproved-user').firestore();
    await assertFails(getDoc(doc(db, 'schools/demo-school')));
    await assertFails(setDoc(schoolDoc(db, 'members/unapproved-user'), {
      uid: 'unapproved-user', role: 'school_admin', status: 'active'
    }));
    await assertFails(setDoc(studentDoc(db, 'student-unapproved'), {
      displayName: 'Unapproved Student', classId: 'class-1'
    }));
  });

  it('allows an administrator to provision a non-admin staff membership', async function () {
    const db = testEnv.authenticatedContext('admin-1').firestore();
    await assertSucceeds(setDoc(schoolDoc(db, 'members/staff-1'), {
      uid: 'staff-1', role: 'staff', status: 'active', displayName: 'Synthetic Staff',
      createdAt: serverTimestamp()
    }));
    await assertFails(setDoc(schoolDoc(db, 'members/admin-new'), {
      uid: 'admin-new', role: 'school_admin', status: 'active'
    }));
  });


  it('requires teachers to query only subjects explicitly assigned to them', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();
      await setDoc(schoolDoc(db, 'subjects/subject-1'), {
        name: 'Synthetic Mathematics', assignedTeacherUids: ['teacher-1']
      });
      await setDoc(schoolDoc(db, 'subjects/subject-2'), {
        name: 'Synthetic Science', assignedTeacherUids: ['teacher-2']
      });
    });
    const db = testEnv.authenticatedContext('teacher-1').firestore();
    const subjects = collection(db, 'schools/demo-school/subjects');
    await assertFails(getDocs(subjects));
    await assertSucceeds(getDocs(query(
      subjects, where('assignedTeacherUids', 'array-contains', 'teacher-1')
    )));
  });

  it('keeps staff data access denied until a separate staff permission matrix is approved', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();
      await setDoc(schoolDoc(db, 'members/staff-1'), {
        uid: 'staff-1', role: 'staff', status: 'active'
      });
      await setDoc(doc(db, 'schools/demo-school/invoices/invoice-1'), {
        studentId: 'student-1', balancePesewas: 12000
      });
    });
    const db = testEnv.authenticatedContext('staff-1').firestore();
    // Active members may read basic school metadata, but no learner or finance records.
    await assertSucceeds(getDoc(doc(db, 'schools/demo-school')));
    await assertFails(getDoc(studentDoc(db, 'student-1')));
    await assertFails(getDoc(doc(db, 'schools/demo-school/invoices/invoice-1')));
  });

  it('denies reads after membership is suspended', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(schoolDoc(context.firestore(), 'members/guardian-1'), {
        uid: 'guardian-1', role: 'guardian', status: 'suspended'
      });
    });
    const db = testEnv.authenticatedContext('guardian-1').firestore();
    await assertFails(getDoc(studentDoc(db, 'student-1')));
  });
  it('allows an administrator to suspend another member without changing their identity or role', async function () {
    const db = testEnv.authenticatedContext('admin-1').firestore();
    await assertSucceeds(updateDoc(schoolDoc(db, 'members/teacher-1'), { status: 'suspended' }));
    await assertFails(getDoc(studentDoc(testEnv.authenticatedContext('teacher-1').firestore(), 'student-1')));
  });

  it('denies an administrator from adding unapproved authorization fields to a membership', async function () {
    const db = testEnv.authenticatedContext('admin-1').firestore();
    await assertFails(updateDoc(schoolDoc(db, 'members/teacher-1'), {
      status: 'suspended',
      permissionOverrides: ['school_admin']
    }));
  });

  it('denies an administrator from changing another member role through a status update', async function () {
    const db = testEnv.authenticatedContext('admin-1').firestore();
    await assertFails(updateDoc(schoolDoc(db, 'members/teacher-1'), {
      role: 'school_admin'
    }));
  });

  it('denies an administrator from suspending their own membership', async function () {
    const db = testEnv.authenticatedContext('admin-1').firestore();
    await assertFails(updateDoc(schoolDoc(db, 'members/admin-1'), { status: 'suspended' }));
  });

  it('does not allow client administrators to suspend or revoke another school administrator', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(schoolDoc(context.firestore(), 'members/admin-2'), {
        uid: 'admin-2', role: 'school_admin', status: 'active',
        displayName: 'Synthetic Admin Two', createdAt: new Date()
      });
    });
    const db = testEnv.authenticatedContext('admin-1').firestore();
    await assertFails(updateDoc(schoolDoc(db, 'members/admin-2'), { status: 'suspended' }));
    await assertFails(updateDoc(schoolDoc(db, 'members/admin-2'), { status: 'revoked' }));
  });

  it('does not allow an administrator to reactivate a suspended membership through client rules', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(schoolDoc(context.firestore(), 'members/teacher-1'), {
        uid: 'teacher-1', role: 'teacher', status: 'suspended',
        displayName: 'Synthetic Teacher', createdAt: new Date()
      });
    });
    const db = testEnv.authenticatedContext('admin-1').firestore();
    await assertFails(updateDoc(schoolDoc(db, 'members/teacher-1'), { status: 'active' }));
  });

  it('does not allow administrators to reactivate a terminally revoked membership', async function () {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(schoolDoc(context.firestore(), 'members/teacher-1'), {
        uid: 'teacher-1', role: 'teacher', status: 'revoked',
        displayName: 'Synthetic Teacher', createdAt: new Date()
      });
    });
    const db = testEnv.authenticatedContext('admin-1').firestore();
    await assertFails(updateDoc(schoolDoc(db, 'members/teacher-1'), { status: 'active' }));
    await assertFails(updateDoc(schoolDoc(db, 'members/teacher-1'), { status: 'suspended' }));
  });

  it('requires a server timestamp and bounded display name for new member provisioning', async function () {
    const db = testEnv.authenticatedContext('admin-1').firestore();
    await assertFails(setDoc(schoolDoc(db, 'members/staff-no-timestamp'), {
      uid: 'staff-no-timestamp', role: 'staff', status: 'active',
      displayName: 'Synthetic Staff', createdAt: new Date('2020-01-01T00:00:00Z')
    }));
    await assertFails(setDoc(schoolDoc(db, 'members/staff-empty-name'), {
      uid: 'staff-empty-name', role: 'staff', status: 'active',
      displayName: '', createdAt: serverTimestamp()
    }));
  });

});
