# Paper-First Rollout Plan

## Purpose

Lion of Judah School Connect is designed for a school that currently keeps most records in paper notebooks. The school does not need an existing digital database, a school-owned server, or a computer lab to begin planning a gradual rollout.

The app should support the school's current paper process first, then help the school move selected records into digital form when management is ready.

## Operating model

### 1. School office as the starting point

An authorized administrator or secretary is the initial records operator. Subject to school approval, this person can:
- Set up academic years, classes, subjects, and staff accounts.
- Enter student and guardian details from the school's approved paper registers.
- Enter information supplied by teachers from paper attendance registers, mark books, and fee ledgers.
- Publish only information that the school has checked and approved.

The office role must not automatically grant access to every private record. Permissions should be limited by role and school policy.

### 2. Teachers can adopt gradually

Teachers may continue using their normal notebooks. Direct phone entry is optional during the introductory phase. If management later approves it, teachers can use their own phones to record attendance, marks, homework, and class notices.

Do not make personal smartphone ownership or mobile-data spending a condition of employment or participation.

### 3. Parents can join gradually

Parents should only see information for children whose relationship to them has been verified by the school. Parent access can begin with announcements and approved published information. The school should provide a non-app communication alternative for parents who do not have smartphones or reliable internet.

### 4. Paper remains a fallback

During the transition, paper registers remain the school's official working records unless management formally changes that policy. Digital entries copied from paper should record who entered them and when. The school should define how corrections are approved and how paper and digital records are reconciled.

## Data entry and privacy safeguards

- Use fictional sample data only during development and demonstrations.
- Do not import real student, guardian, staff, attendance, result, or fee records until school management authorizes the project and approves the data-handling process.
- Collect only the information needed for an agreed school purpose.
- Verify parent/guardian relationships before granting access to a child's records.
- Give each staff member an individual account; avoid shared passwords.
- Restrict student, results, attendance, and fee information by role.
- Keep an audit trail for important changes and record who entered information from paper.
- Agree with the school on retention, correction, backup, and account-removal procedures before live use.

## Connectivity and hosting

A cloud service is one possible way for approved users on different phones to share records. It is not a computer that the school must buy or operate. However, a cloud service still needs an internet connection at the time of synchronization, a secure configuration, backups, and an accountable administrator.

The app should save supported work locally when offline and synchronize it when a connection returns. Offline storage on one phone is not the same as a shared school database: other users cannot see that information until it has safely synchronized.

Any free hosting or database tier has limits and may change. Confirm capacity, cost, data location, backup, and security requirements before production use. Do not promise unlimited free hosting.

## Suggested phased introduction

1. **Discovery and approval:** meet management; confirm who is authorized, what records exist, which processes they want to improve, and whether teachers may use personal phones.
2. **Office pilot with sample data:** demonstrate the administrator workflow using fictional records only.
3. **Small approved pilot:** if management agrees, select one class or a small group and enter only the minimum approved real data.
4. **Teacher participation:** invite teachers to use direct phone entry where practical; retain paper as a fallback during the transition.
5. **Parent access:** verify guardians and introduce parent access with an alternative for families without smartphones or dependable internet.
6. **Wider rollout:** expand only after the school reviews accuracy, usability, privacy, connectivity, support, and ongoing costs.

## Decisions required from school management

Before live deployment, obtain answers to these questions:
- Who is the accountable school owner/administrator for the system?
- Who may create and correct student, guardian, attendance, result, and fee records?
- Which paper registers are authoritative during the transition?
- May teachers use personal phones, and what alternative will be available?
- Which parent communication channels are acceptable?
- What internet access is available, and who pays for it?
- What hosting and backup costs, if any, can the school approve?
- Who handles account recovery, staff departures, parent disputes, and data corrections?

## Current project status

This document records the intended rollout approach; it does not mean that a school has approved the system, that real school data has been loaded, or that a production cloud service is deployed. The app must not be presented as production-ready until authentication, hosting, backups, security review, and school approval are complete.
