# Initial Data Model

All school-owned entities include school_id and audit timestamps.

## Core entities
- schools: name, branding, locale, settings.
- users: authentication identity and account status.
- school_memberships: user, school, role, status.
- students: admission number, name, class status and limited profile fields.
- guardians: guardian profile and contact preferences.
- student_guardians: verified relationship and permissions.
- staff: staff profile and employment status.
- classes, streams, subjects and teaching_assignments.
- academic_years and terms.
- attendance_sessions and attendance_records.
- assessments, assessment_marks, grading_schemes and report_cards.
- fee_structures, student_invoices, fee_entries and receipts.
- announcements, conversations, messages and voice_attachments.
- homework, learning_resources and homework_submissions.
- notifications, notification_preferences and audit_events.
- sync_operations / client outbox records.

## Integrity
- Student admission number unique within a school.
- One attendance record per student/session.
- Parent-child links verified by authorized school staff.
- Teachers may have multiple teaching assignments.
- Fee entries have unique references and audit history.
- Academic history remains linked to its year/term and is retained during promotion.
- Financial and academic deletion follows school-approved retention rules.
