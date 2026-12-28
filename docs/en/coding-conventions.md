# Matchfield coding conventions

Use these conventions for new backend code unless nearby established code provides a stronger pattern. The repository is still a skeleton, so keep rules practical and avoid adding architecture for symmetry alone.

## Java and Maven

- Target Java 25 and the Maven/Spring Boot versions declared in `backend/pom.xml`.
- Use the existing Maven modules. Check a module's POM before adding dependencies or importing a class from another module.
- Keep module dependencies acyclic. Add dependencies only for a concrete feature contract.
- Use UTF-8 source and resource files.
- Follow standard Java naming: `UpperCamelCase` types, `lowerCamelCase` methods/fields, uppercase underscore constants, domain-specific names instead of unexplained abbreviations.
- Prefer immutable request/response/value data. Java records are suitable for simple DTOs/public contracts; do not use them automatically for mutable persistence entities.
- Prefer constructor injection. Avoid field injection, service locators, and mutable static application state.
- Do not add Lombok, MapStruct, or another library unless the task requires it and the project adopts it deliberately.

## Modules and packages

- Put business rules/use cases in the owning feature module.
- `api` is the deliberate public module contract. Keep it small and free of implementation/persistence dependencies.
- `internal` implementation is private to its module. Do not import another module's internal type.
- Keep repositories, ORM entities, database mappings, and external provider SDK types internal.
- `common` is only for small concepts shared by multiple modules. Do not place a feature's domain objects, services, or data fields there. `BaseEntity` does not impose an ID strategy; each business entity declares its ID mapping in its owning module.
- `infrastructure` implements technical concerns. Feature modules should depend on explicit contracts, not infrastructure implementation details.
- `matchfield-app` starts and composes the application; avoid business logic there.
- Add application/domain/adapter packages when they clarify real behavior. Do not create empty layers for every CRUD operation.

## Application and domain code

- Use explicit use-case methods that express business intent, e.g. `acceptChallenge`, rather than generic mutation endpoints/services.
- Put transaction boundaries around use cases that change one module's state. Keep provider calls, email, push, and R2 uploads outside long-running database transactions.
- Model aggregates around consistency/invariants, not one aggregate per table. Use value objects for concepts with validation/behavior when that reduces invalid states.
- Keep domain policy independent of HTTP request objects and persistence entities.
- Validate input at the boundary and enforce business invariants inside the use case/domain as well.
- Use stable domain/application error codes. Map them to HTTP responses in the web adapter.
- Make state transitions explicit and reject illegal transitions.

## Persistence and configuration

- Keep a module's persistence adapter/repository with the module that owns the data.
- Use database constraints for uniqueness and referential/scope integrity; use transactions/locking for concurrent business rules.
- Persist timestamps as UTC `TIMESTAMPTZ`, money as integer minor units, and IDs as Snowflake `BIGINT` where the design calls for it.
- Entities that use Snowflake annotate their `@Id` field with `@SnowflakeGenerated`; entities using another strategy declare that generator themselves. `@SnowflakeGenerated` is a Hibernate extension; do not also add `@GeneratedValue` to the same ID.
- Keep migration files versioned and immutable after application when a migration tool is established. Do not create migrations before checking the project's migration setup.
- Externalize configuration and secrets. Do not commit real credentials, local tokens, production URLs with secrets, or private keys.
- Avoid logging PII, access tokens, password data, raw invitation/Match Now codes, signed URLs, and provider secrets.

## Security and localization

- Treat JWT as principal identity. Do not trust role/permission claims as current team/club authorization truth.
- Check exact target scope and active membership in backend use cases/authorization service.
- Keep role and permission codes stable, explicit and scoped. Deny by default.
- User-facing system text uses message/resource bundles with Vietnamese and English values. Persist translation keys for system-managed catalog labels, not a single-language display sentence.
- Keep user-authored names/descriptions as authored; do not silently translate or overwrite them.

## Testing and quality

- Add focused tests for domain invariants, state transitions, authorization boundaries, idempotency, and concurrency-sensitive behavior.
- Prefer plain unit tests for deterministic domain rules. Use Spring/application/integration tests when behavior depends on wiring, persistence, or security filters.
- Place tests under the same Maven module and mirror main package names under `src/test/java`.
- Do not mock every collaborator by default; choose the smallest test boundary that verifies the behavior.
- Run the focused Maven module build/test when the task calls for validation. Report exact commands and results; do not claim tests passed if they were not run.
- No formatting/lint tool is currently established. Follow existing style and avoid introducing a formatter/quality plugin without a project decision.

## Frontend when initialized

- Target is React + TypeScript + Vite, but `web/` currently has no manifest/source. Do not add frontend files until the task initializes that toolchain.
- Use strict TypeScript, feature-oriented UI modules, and a typed API client once conventions are established.
- Keep authorization enforcement on the backend; frontend permission data only controls presentation.
