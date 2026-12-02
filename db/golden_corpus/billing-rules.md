# Billing rules

## Invoice timing

Invoices are generated on the first working day of the month for the month just
ended. Usage recorded after generation lands on the next invoice; we never
reissue a closed invoice to add late usage.

## Proration

Mid-cycle upgrades are prorated to the day. Downgrades are not prorated: the
lower rate starts at the next cycle, so a customer who downgrades on day 3 still
pays the higher rate for that month.

## Refunds

Refunds take 5 working days to reach the customer's bank. We refund to the
original payment method only. Partial refunds are allowed; a partial refund on a
prorated invoice recalculates from the daily rate, not the monthly one.

## Dunning

A failed payment retries after 1, 3, and 7 days. After the third failure the
account moves to read-only, which blocks uploads and asking but keeps existing
documents readable. Accounts are never deleted for non-payment.
