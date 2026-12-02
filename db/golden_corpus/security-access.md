# Security and access control

## Who approves what

Production database access needs the requester's manager and one member of
platform. Read-only analytics access needs the manager alone. Nobody approves
their own request, including platform.

## Credentials

Secrets live in the vault, never in a repository or a ticket. A secret that
reaches a ticket is treated as leaked and rotated the same day, even if the
ticket was private.

## Rotation

Service credentials rotate every 90 days. Personal production credentials expire
after 7 days and are not rotated; a new request is raised instead.

## Offboarding

Access is revoked on the last working day, not at the end of the notice period.
The leaver's manager confirms in writing that laptops and hardware keys are
back before the account is closed.

## Third parties

A contractor gets the same 7-day production window as an employee and needs a
signed NDA on file first. Contractor accounts are reviewed monthly and closed if
the engagement has ended.
