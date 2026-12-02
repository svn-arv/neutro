# New engineer onboarding

## Day one

Accounts are created before the start date: email, source control, and the
staging console. Ask the hiring manager, not IT, if something is missing on day
one. Production access is never granted on day one.

## Access requests

Production database access needs a written reason and a second approver. Access
is granted for 7 days and expires automatically. Renewals need a fresh request;
there is no permanent production access for engineers.

## Local setup

The app runs on Postgres with the pgvector extension. Run the setup script, seed
the development database, then log in on the account subdomain rather than
localhost, since tenancy is resolved from the subdomain.

## First contribution

The expectation is a merged change in the first week, however small. Pair with
the person who reviewed your take-home. Ship behind the existing test suite; a
change without a test that would fail before it is not ready.
