# Matchfield agent instructions

## Read first

- Read `docs/knowledge/matchfield.md` for complete product and repository context. If a copy exists at `.agents/knowledge/matchfield.md`, keep it synchronized with this file.
- Read the matching language guide in `docs/en/` or `docs/vi/` before changing architecture, database, security, business rules, API behavior, or coding conventions.
- Start with `architecture.md` for repository/stack boundaries and `database.md` for schema/persistence. Read `security.md` and `business-rules.md` before authorization or domain changes.
- `docs/database-schema.md` is a bilingual index to the detailed database design.
- Keep implemented facts separate from proposals. The repository is an early skeleton; a design document does not mean its integration is already wired.

## Architecture rules

- Backend is a Maven modular monolith. Put domain behavior in its owning feature module. `matchfield-app` is the executable/composition root and must not own business rules.
- `common` contains small, genuinely shared types. `infrastructure` contains technical configuration/adapters, not domain behavior.
- Use a module's `api` package for intentional cross-module contracts. Never import another Maven module's `internal` classes, repositories, or persistence entities.
- Check the current module POM dependency graph before adding dependencies. Keep it acyclic and avoid adding a module unless ownership boundaries require it.
- Keep persistence entities and provider SDK types inside their owning modules.

## Data and security rules

- Planned database is PostgreSQL/PostGIS. The schema document is logical design until persistence and migrations are implemented.
- Use Snowflake `BIGINT` IDs where designed; expose 64-bit IDs to JavaScript as strings. Persist instants as UTC `TIMESTAMPTZ` and money as integer minor units.
- RBAC scopes are `SYSTEM`, `CLUB`, and `TEAM`. Resolve the target on the server, require active account/membership in that exact scope, and deny cross-scope access by default.
- JWT proves principal identity. Do not treat mutable club/team permissions in a long-lived token as authorization truth.
- Keep R2 and Resend credentials out of source and logs. Do not claim those integrations are implemented until code/configuration exists.
- Keep system text available in Vietnamese and English using the existing message-resource convention.

## Work and handoff

- Inspect nearby source, POMs, and tests before editing. Preserve unrelated user changes and keep the diff focused.
- Add or update focused tests for behavior when an appropriate test setup exists. Report exactly which checks were run; do not claim unrun checks passed.
- Do not add broad frameworks, dependencies, empty architecture layers, or generated files without a concrete need.
- Update the architecture/schema docs when a decision changes, and label the change as implemented or proposed.
- In the final response, summarize changed files, important decisions, checks run, and remaining uncertainty.
