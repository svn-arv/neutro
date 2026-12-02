# Support escalation

## Severity levels

| Level | Meaning | First response | Owner |
| --- | --- | --- | --- |
| S1 | Search or ask is down for an account | 15 minutes | on-call engineer |
| S2 | Embedding backlog over 30 minutes | 2 hours | platform |
| S3 | Wrong or missing citation on one answer | 1 working day | support |
| S4 | Cosmetic or copy issue | next sprint | product |

## On-call

On-call runs weekly, handover on Monday at 10:00 SGT. The on-call engineer owns
S1 and S2 until resolved or handed over explicitly in the incident channel.
Silence is not a handover.

## Escalating an answer complaint

An S3 starts as a support ticket with the exact question, the account subdomain,
and a screenshot of the citations. Support reproduces it before escalating,
because most reports turn out to be a document that was never uploaded rather
than a retrieval fault.

## Post-incident

Every S1 gets a written note within 2 working days: what broke, what the
customer saw, and the one change that stops a repeat. Notes go in the knowledge
base, which is how they end up answerable here.
