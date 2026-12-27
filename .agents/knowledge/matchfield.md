# Matchfield — complete agent knowledge

This is the central project-context file for coding agents. It summarizes the product, architecture, stack, module ownership, security and repository state, and links to detailed conventions. Treat it as the entry point, not as proof that every target component is implemented.

## 1. Read the detailed guides

Choose the language matching the task/user. The English and Vietnamese guides are intended to describe the same decisions.

| Topic | English | Tiếng Việt |
|---|---|---|
| Architecture and tech stack | [English](../../docs/en/architecture.md) | [Tiếng Việt](../../docs/vi/architecture.md) |
| Database and persistence | [English](../../docs/en/database.md) | [Tiếng Việt](../../docs/vi/database.md) |
| Security | [English](../../docs/en/security.md) | [Tiếng Việt](../../docs/vi/security.md) |
| Business rules | [English](../../docs/en/business-rules.md) | [Tiếng Việt](../../docs/vi/business-rules.md) |
| HTTP/API conventions | [English](../../docs/en/api-conventions.md) | [Tiếng Việt](../../docs/vi/api-conventions.md) |
| Coding conventions | [English](../../docs/en/coding-conventions.md) | [Tiếng Việt](../../docs/vi/coding-conventions.md) |

`docs/database-schema.md` is a language index. The full field-by-field logical schema is in `docs/en/database.md` and `docs/vi/database.md`.

## 2. Product purpose

Matchfield is a multi-sport platform for players and teams to discover nearby opponents and organize games. Product goals include:

- A user can play several sports and belong to several teams.
- Teams can be independent or belong to one club.
- Team leaders can create an activity, invite members, collect RSVP responses, and record attendance.
- Teams can search for nearby opponents, send challenges, propose a time/venue, and connect quickly through a short-lived Match Now code.
- Fixtures and results can be confirmed; verified matches enable team reviews and reputation events.
- Users can track shared match expenses and settlements.
- System text supports Vietnamese and English.

Public trust is centered on verified team-to-team reviews. Individual feedback is private by default and does not automatically create a public personal rating.

## 3. Repository facts versus target design

The repo is an early skeleton. Keep these status categories clear:

- **Implemented/verified**: visible in source, POM, configuration, or tests now.
- **Designed/proposed**: described in docs but not yet wired or implemented.
- **Open**: requires a product/architecture decision.

Never claim an integration is implemented just because it appears in a design document.

### Verified current state

- Backend is a Maven multi-module project with coordinates `com.matchfield:matchfield-parent:1.0-SNAPSHOT`.
- Parent declares Java 25 and Spring Boot dependency management 4.2.1.
- `matchfield-app` is the Spring Boot executable and declares Spring MVC, Actuator, JUnit Jupiter, and dependencies on the feature modules.
- Parent manages Maven compiler plugin 3.16.0 and Surefire 3.6.1.
- App localization resources exist: `messages.properties` and `messages_en.properties`.
- `matchfield-common` contains an `ApiResponse` envelope, `ErrorCode`/`AppException`, and a global REST exception handler. It maps application, routing, content-negotiation, request binding/validation/type, oversized upload, data-integrity, optimistic-lock, and unexpected errors to HTTP statuses; current error messages are English and generic server errors do not expose exception details. Spring Security authentication/authorization handlers are not present.
- Feature modules mostly contain POMs and `api`/`internal` package markers; do not assume domain implementations exist.
- `matchfield-common` declares the `IdGenerator` contract and Hibernate `@SnowflakeGenerated` adapter. `BaseEntity` does not define an ID; each entity owns its ID mapping and may annotate it with `@SnowflakeGenerated`. `matchfield-infrastructure` implements a synchronized Snowflake generator and Spring configuration using 41 timestamp bits, 10 worker bits, and 12 sequence bits. Its fixed epoch is `2026-01-01T00:00:00Z`; clock rollback fails fast and sequence rollover waits for the next millisecond. `SNOWFLAKE_WORKER_ID` defaults to 0 for local single-instance use.
- `matchfield-app` declares the PostgreSQL JDBC driver, Flyway starter, and Flyway PostgreSQL module. `application.yml` configures an environment-driven datasource (`DB_URL`, `DB_USERNAME`, `DB_PASSWORD`) and sets Hibernate schema mode to `validate`; JPA is currently available transitively through `matchfield-common`. Identity V1 SQL is centrally managed at `matchfield-app/src/main/resources/db/migration`; execution against a real database has not been verified. PostGIS setup is not wired yet.
- `web/` has no frontend manifest/source. `.github/workflows/` has six manual-only scaffolds with no actual checks or deployment steps.
- R2, Resend, Spring Security/JWT, a running PostgreSQL/PostGIS service, Redis, and Vault are not currently verified as integrated dependencies/services.

### Target stack

| Area | Direction | Status |
|---|---|---|
| Backend | Java 25, Spring Boot 4.2.1, Maven modular monolith | Base configuration exists; domain code is incomplete |
| Web API | JSON REST with Spring MVC | Starter exists; API contracts are not yet implemented |
| Frontend | React + TypeScript + Vite | Planned; web directory is empty |
| Database | PostgreSQL 17 + PostGIS | Logical schema design exists; datasource/JDBC driver are configured, but PostGIS is not wired yet |
| Migrations | Flyway runs migrations at app startup | Starter and PostgreSQL module are declared; central identity V1 exists, but execution against a real database is not verified |
| Persistence | JPA/Hibernate for ordinary aggregate persistence, explicit SQL/JDBC for spatial queries, locks and specialized queries | Recommendation, not implemented |
| Authentication | Spring Security and short-lived JWT access tokens | Planned; not currently wired |
| Authorization | Scoped RBAC with admin-configurable grants between seeded roles and seeded permission codes | Logical design exists; not implemented |
| IDs | Custom Snowflake generator in infrastructure behind a common `IdGenerator` contract | Single-process algorithm and configuration are implemented; unique worker allocation for multiple instances remains open |
| Object storage | Cloudflare R2 via an S3-compatible adapter | Planned |
| Email | Resend via notification adapter/outbox | Planned |
| Cache/rate limiting | Redis optional for multi-instance shared cache/distributed rate limits | Not currently needed for initial implementation; PostgreSQL stays authoritative |
| Secret management | CI secrets + deployment platform secret manager/environment injection | Recommended initially; HashiCorp Vault is not required now |
| CI | GitHub Actions with Maven checks, future frontend checks, React Doctor, Knip, Sonar | Desired direction; manual-only scaffold files exist, but no checks run yet |

## 4. Architecture and module ownership

Matchfield is a **modular monolith**, not a set of microservices. `matchfield-app` composes modules into one process. Calls between modules are in-process Java calls through public contracts. Use an outbox/event for asynchronous work such as notification delivery; do not use HTTP between modules inside the same app.

| Maven module | Domain ownership |
|---|---|
| `matchfield-common` | Small shared contracts and Hibernate Snowflake annotation/adapter; feature entity fields and ID mappings remain module-owned |
| `matchfield-infrastructure` | Technical configuration/adapters, including the Snowflake implementation area |
| `matchfield-catalog` | Sports, formats and venues |
| `matchfield-identity` | Login accounts, external identities, role/permission catalog |
| `matchfield-user` | User profile, per-sport profile and stored-object metadata |
| `matchfield-community` | Clubs, divisions, teams and memberships |
| `matchfield-activity` | Activities, sides, invitations, RSVP, attendance and schedule commitments |
| `matchfield-matchmaking` | Team discovery, challenges, proposals and Match Now |
| `matchfield-competition` | Competition events, fixtures and result submissions |
| `matchfield-billing` | Activity expenses, shares and settlements |
| `matchfield-trust` | Match confirmation, team reviews, reputation and disputes |
| `matchfield-notification` | Outbox, inbox, push subscriptions and delivery |
| `matchfield-admin` | Moderation cases and actions |
| `matchfield-app` | Executable entry point and composition root only |

### Current direct Maven dependency graph

```text
infrastructure -> common
user -> catalog
community -> catalog
activity -> common, community, catalog
matchmaking -> common, community, catalog, activity
competition -> catalog, activity
billing -> activity
trust -> community, activity
admin -> identity, trust
app -> common, infrastructure, catalog, identity, user, community,
       activity, matchmaking, competition, billing, trust, notification, admin
```

`common`, `catalog`, `identity`, and `notification` currently have no feature-module dependencies in their POMs. Inspect POMs before changing this graph; keep dependencies acyclic.

### Module code boundary

```text
com.matchfield.<module>
├── api/                         # deliberate public Java contracts
└── internal/
    ├── adapter/in/web/          # HTTP adapter where needed
    ├── application/             # use cases and transaction orchestration
    ├── domain/                  # rules, aggregates, value objects as useful
    └── adapter/out/             # persistence/provider adapters
```

- `api` is not the same as the external HTTP API. It is the module's public Java surface.
- Other modules must never import another module's `internal` types, repositories, persistence entities, or implementation services.
- Put domain rules in the owning module, not in `app`, `common`, or `infrastructure`.
- Use a light hexagonal/DDD structure when it expresses real ownership/invariants. Do not create empty layers or one aggregate per table for symmetry.
- Keep persistence entities and external provider SDK types internal.
- The detailed proposed folder layout and folder/module communication diagrams are in section 4 of the architecture guides; the current module tree is still only a skeleton.

## 5. Database direction

The full logical design is in the language-specific `database.md` documents. Identity V1 SQL is centrally managed in app resources and Flyway dependencies are wired; execution against a real database is not verified, and remaining module schemas are logical design.

- PostgreSQL 17 + PostGIS is the target.
- Table ownership follows module boundaries, with schemas `identity`, `user_data`, `catalog`, `community`, `activity`, `matchmaking`, `competition`, `billing`, `trust`, `notification`, `admin`, `platform`.
- The logical account table is `identity.users`; `phone` stores E.164, `password` stores an encoded password hash, and `active` is a soft-delete/UI visibility flag separate from account `status`. Entities extending `BaseEntity` map `created_at`, `updated_at`, `created_by`, `updated_by`, and `active`.
- Identity role and permission catalogs store direct English `name`/`description` text, not i18n keys.
- Snowflake IDs are `BIGINT`; serialize 64-bit IDs as JSON strings for JavaScript clients.
- Persist instants as UTC `TIMESTAMPTZ`; store VND as integer minor units.
- R2 stores bytes; PostgreSQL stores owner, purpose, object key, content type, size/checksum and lifecycle state. Do not use expiring signed URLs as canonical references.
- Use constraints for state/uniqueness/scope integrity and indexes for actual lookups. Nearby queries use PostGIS geography/GiST and `ST_DWithin`.
- Datasource and Flyway dependency configuration plus centrally managed identity V1 SQL exist; persistence implementation is not present yet and migration execution is not verified.
- Open policy decisions include account erasure/anonymization, evidence retention, sport-specific score schema, result verification, and exact expense/venue flows.

## 6. Scoped RBAC and JWT

### Scopes and assignment

The three scopes are `SYSTEM`, `CLUB`, and `TEAM`.

- Role types and permission codes are defined by backend code and seeded into `identity.access_role` and `identity.permission`.
- `identity.role_permission` is data-controlled: a row grants the permission to that role; missing row means deny. System admin can edit grants for existing assignable roles. Admin cannot invent a permission action the backend does not implement.
- A system role is stored on `users`; club/team role is stored on the matching membership.
- A role applies only in its scope and resource. A user can be captain in Team A and a member in Team B; rights do not flow between teams or from team to club.
- Role-permission mapping is global per role type. A `TEAM/CAPTAIN` grant applies to every active captain membership, not a single team. Per-tenant permission overrides are not in scope.
- `role_permission` composite FKs and fixed scope discriminator columns on user/membership role assignments prevent cross-scope mapping at the database level.
- `SYSTEM_ADMIN` is protected from UI edits that would remove policy-management ability.

### Request authorization

1. Verify JWT signature, issuer, audience, expiry and relevant session claims.
2. Use `sub` as principal identity. JWT does not carry a long-lived snapshot of all mutable team/club rights.
3. Resolve the target resource and its scope on the server.
4. Require an active account and, for club/team work, an active membership in that exact resource.
5. Check that the role has the required permission in the same scope; deny by default.

Do not trust the user's role, permission, club ID or team ID from request input without validating it against persisted membership. UI hiding a button is not authorization.

### Performance and Redis

- Do not load permissions for all users into `UserDetails`. Login loads one account; JWT requests identify the principal. Each protected action checks only the relevant scope membership/grant.
- Start with indexed PostgreSQL lookups. One exact membership/permission lookup is preferable to a broad user/permission load.
- Cache the small role-to-permission map only when measured useful. Role/membership revocation must take effect promptly.
- Redis is optional for shared cache/distributed rate limits in a multi-instance deployment. PostgreSQL remains source of truth for role assignment, grants, Match Now redemption and notification/outbox data.

## 7. Product business rules

- Users may be active in multiple teams. A team is independent or belongs to one club.
- Club and team memberships are independent; only active membership grants permissions.
- Team/club ownership transfer is explicit and atomic; keep at most one active owner.
- Activity has one or two sides. Friendly match has two; practice/open play may have one. End time must be after start.
- One RSVP per user/activity. Capacity reservation must handle concurrent requests transactionally. Attendance is a separate record from RSVP.
- Schedule overlap may warn; do not hard-block unless policy decides it.
- Match Now uses a short-lived high-entropy code stored as HMAC, with strict rate limits, expiry, no self-match, and idempotent redemption. PostgreSQL owns durable redemption state.
- Competition event can contain many two-sided fixtures. Fixture roster is snapshotted so later team membership changes do not rewrite match history.
- Result is verified only under the selected confirmation/dispute policy. Reviews are allowed only for verified matches.
- Public review is one team-to-team review per direction per fixture. Member feedback is private by default.
- Reputation is team-focused and event-ledger-based. Corrections/recovery create a new event; old events are not edited. Snapshot is rebuildable.
- Billing is expense tracking/settlement, not card processing or a payment-provider ledger.
- Write outbox events in the business transaction; send email/push asynchronously with idempotent retries.

## 8. API conventions

- Proposed external API is HTTPS JSON under `/api/v1`; this path convention is not yet implemented.
- Use resource names, camelCase JSON, stable English enum/error codes, explicit request/response DTOs.
- Serialize Snowflake/64-bit IDs as strings; use ISO-8601 UTC timestamps; use integer amount minor units plus currency.
- Use standard HTTP statuses and one consistent safe problem-details/error format. Never expose SQL, stack traces or security internals.
- Validate at HTTP boundary and enforce domain invariants in the use case. Use bounded deterministic pagination.
- Use idempotency keys for duplicate-sensitive create/redeem/settlement actions.
- Use translation keys/error codes for system text; resolve human text in Vietnamese/English.
- API/module contracts do not expose persistence entities. Inter-module calls stay in-process through `api` packages.

## 9. External services, secrets and operations

- R2 and Resend are planned adapters, not current dependencies. Domain modules should call module-owned ports; do not leak provider SDK types.
- Use GitHub Actions secret storage and deployment platform secret manager/environment injection first. Do not commit real credentials or `.env` values.
- HashiCorp Vault is not required for the current single modular monolith. Reconsider it for dynamic credentials, centralized rotation/audit, or multiple independently deployed services. Self-managed Vault adds operations; HCP Vault adds managed-service cost.
- Redis is not a secret store. Do not make Redis the sole durable store for business data.
- Actuator is present as a base; metrics exporters, tracing backend, deployment platform and secret-manager integration are not selected/implemented.
- CI target is Maven checks plus frontend lint/typecheck/tests, React Doctor, Knip and Sonar after frontend/workflows are initialized. Do not refer to absent workflows/scripts as existing.

## 10. Snowflake status and learning preference

Snowflake work lives under `matchfield-infrastructure/src/main/java/com/matchfield/infrastructure/id/`.

- Bit allocation is 41 timestamp bits, 10 worker bits, and 12 sequence bits. A 2026-01-01 UTC epoch is fixed in code; the timestamp field lasts about 69 years from that epoch.
- The generator is synchronized per instance, fails fast when the clock moves backwards, waits for the next millisecond after sequence rollover, and validates worker/timestamp ranges.
- `SNOWFLAKE_WORKER_ID` defaults to 0 for local single-instance development. A worker ID must never be shared by two live instances; deployment coordination or a future lease with heartbeat, expiry, and fencing is required for multiple instances.
- IDs are Java `long` / PostgreSQL `BIGINT` where designed; serialize 64-bit IDs as JSON strings. `@SnowflakeGenerated` uses Hibernate's pre-insert generator path and delegates to the shared Spring `IdGenerator` bean. Apply it only to entity IDs that use Snowflake; other entities may declare a different strategy.
- The user wants to understand the custom generator. When changing it, explain timestamp offset, worker field, sequence, bit shifts, synchronization, clock rollback and rollover. Do not silently replace it with a library.

## 11. Agent workflow

1. Read the root `AGENTS.md`, this knowledge file, the appropriate language guides, and the target module POM/source/tests.
2. Confirm whether a component is implemented, proposed, or open before changing/claiming it.
3. Make the change in the owning module; preserve unrelated user work and keep the diff focused.
4. Add/update focused tests for behavior where a suitable test setup exists. Run only the requested/relevant checks and state exactly what ran.
5. If architecture, schema, security or business policy changes, update both English and Vietnamese guides in the same task.
6. Final handoff states files changed, decisions made, checks run, and remaining unknowns.
