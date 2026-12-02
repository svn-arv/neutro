# Incident runbook

What to actually do during an incident. Severity definitions and response times
live in the escalation policy, not here.

## Opening

Open the incident channel first, before investigating. Name it for the symptom
the customer sees, not the cause you suspect, because the cause is usually wrong
for the first twenty minutes.

## Roles

One incident lead, one scribe, everyone else is hands. The lead does not debug.
If the lead is debugging, nobody is running the incident and the handover at the
end will be missing.

## Communicating

Post an update every 30 minutes even when there is nothing new, because silence
reads as an outage getting worse. Customer-facing updates go out through
support, never directly from an engineer.

## Rolling back

Roll back before you diagnose. A rollback that turns out to be unnecessary costs
one deploy; a diagnosis under load costs the outage.

## Closing

The lead declares the incident over, not the person who fixed it. Closing needs
the customer-visible symptom gone, not just the alert cleared.
