# Matchfield business rules

These rules describe the current product direction. Keep implementation and this document aligned; mark any policy that is still undecided instead of guessing.

## Accounts, clubs and teams

- A person has one account and may have a profile for each supported sport.
- One user may be an active member of multiple teams at the same time.
- A team may be independent (`club_id = NULL`) or belong to one club. It does not belong to multiple clubs.
- Club membership and team membership are independent. A team role does not grant club rights; a club role does not automatically manage team operations.
- Membership states include pending, active, rejected, left, and removed. Only active memberships grant scoped permissions.
- Team and club owners are scoped to their own resource. Ownership transfer must be explicit and atomic; enforce at most one active owner per club/team.
- Each team is associated with a sport and may optionally select a sport format. A user can join teams for different sports.

## Activities and attendance

- An activity is created by an authorized user for practice, friendly match, open play, or competition.
- An activity has one or two sides. A friendly fixture has two sides; practice/open play may have one. A side may reference a team or represent individual participants.
- Activity time has a start and end, with end later than start. A venue is optional until confirmed.
- Visibility controls discovery: public, unlisted-by-link, or private. A share invitation has a hash-only token, optional expiry/use limit, and revocation support.
- RSVP is unique per user and activity. Status is one of going, waitlisted, declined, cancelled. RSVP change time is updated when the user changes their response.
- Capacity must be enforced transactionally. Concurrent requests cannot overbook a side. Do not rely on an unlocked count query.
- Attendance is separate from RSVP and records present, no-show, or excused, with the actor and time that marked it.
- Accepted schedule commitments can warn about overlaps. Overlap is not a hard block unless product policy explicitly chooses that behavior.
- Cancellation/completion transitions must be explicit; do not allow arbitrary state jumps from client input.

## Opponent discovery and Match Now

- Search may filter teams by sport/format, approximate location, radius, and self-reported/team level settings.
- A challenge can target a known team or be open for discovery. Teams may propose another time or venue before accepting.
- Match Now code is short-lived and tied to an issuing team and match context. Another authorized team can submit it as a request; matching creates/links a challenge and is atomic.
- Store a keyed HMAC/hash of the code, not the raw code. Enforce expiry, attempt rate limits, no self-match, and idempotent redemption.
- PostgreSQL is authoritative for code status/redemption. Redis, if added, may accelerate limits/cache but must not be the only durable record.

## Competitions and results

- A competition event can contain multiple fixtures. Each fixture has two sides, even when the event has many rounds.
- A fixture may link to an activity or exist as an external/scheduled match.
- Roster membership is snapshotted for the fixture so later team changes do not rewrite historical participants.
- A result submission is associated with a fixture and reporting side. Score JSON must be validated against the sport format, not accepted as arbitrary JSON.
- Result reaches verified/completed state only under a chosen policy: e.g. both sides confirm, or an administrator resolves a dispute. The exact policy remains a product decision.
- Review eligibility begins only after the fixture is verified. A team may review the opposing team once per fixture.

## Trust and reputation

- Public reviews are team-to-team and tied to a verified fixture. A review from a non-participant or duplicate direction is rejected.
- Individual feedback is private by default and is not a public individual rating in the initial design.
- Reputation is team-focused. Keep an append-only event ledger with reason and source; corrections/recovery add new events rather than rewriting old events.
- A reputation snapshot is a rebuildable projection, not the source of truth. Show match/review counts to give the score context.
- Disputes may concern result, attendance/no-show, behavior, or review. Evidence is private and access-controlled.

## Expenses and notifications

- An activity expense has one payer and explicit per-user shares. Use integer VND units.
- Confirmed expense shares must sum to the expense total. A settlement records a claimed repayment and confirmation; it is not a payment-provider ledger.
- Write notification outbox events in the same transaction as business changes. Delivery is asynchronous, retried idempotently, and tracked by channel.
- Store in-app notification translation keys and parameters; render in the user's locale (`vi` or `en`). Respect per-category/channel preferences where policy permits.

## Cross-cutting invariants

- Authorization uses the exact target scope and active membership; never infer authority from a different team/club.
- External messages, email, push, and file uploads must not be sent inside a long-running database transaction.
- IDs are Snowflake `BIGINT`; API representation is a string. Money is integer; instants are UTC.
- Use unique constraints/idempotency for duplicate-sensitive operations and audit sensitive administrative changes.
- Define state transitions in application/domain code and back them with database constraints where possible.

## Decisions not yet final

- Match result confirmation thresholds and dispute override policy.
- Per-sport score JSON schemas and tie/winner handling.
- Exact venue booking/payment and expense settlement workflow.
- Account deletion/anonymization and evidence-retention periods.
- Whether overlapping schedule commitments merely warn or block.
