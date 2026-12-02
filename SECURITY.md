# Security Policy

## Supported versions

Security fixes are made against the latest code on the `main` branch. There is no production release yet.

## Reporting a vulnerability

Please do not publish passwords, access tokens, private keys, student records, guardian details, screenshots containing personal information, or exploit instructions in a public issue.

Report suspected vulnerabilities privately to the repository owner through GitHub. If GitHub private vulnerability reporting is available for this repository, use that feature. Include:
- The affected file, endpoint, or workflow.
- A short description of the security impact.
- Safe reproduction steps using synthetic data only.

Do not access, copy, or test against real school or student information.

## Data and deployment status

This repository is a development project. It is not approved for production student data. Do not deploy it with real student information until the school has authorized the processing, a production identity provider and hosting environment have been approved, backups and recovery have been tested, and an independent security review has been completed.

Never commit credentials, signing keys, production connection strings, real student or guardian data, or private school records. Store runtime secrets in the hosting provider's secret manager, never in the Android app or repository.
