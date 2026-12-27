# Matchfield — tech stack and architecture

This document separates **verified repository state** from the **target design**. Agents must not describe planned technology as implemented technology.

## 1. Product context

Matchfield is a multi-sport platform for discovering nearby teams/opponents and arranging games. Main domains are accounts and profiles, clubs and teams, activities and attendance, matchmaking, competitions/results, expenses, trust/reputation, notifications, and moderation.

## 2. Technology stack

### Verified in the repository today

| Area | Current state |
|---|---|
| Backend language | Java 25 (`maven.compiler.release`) |
| Backend framework | Spring Boot dependency management 4.2.1 |
| Build | Maven parent project, version `1.0-SNAPSHOT`; compiler plugin 3.16.0 and Surefire 3.6.1 are managed in the parent |
| HTTP | `spring-boot-starter-webmvc` is declared in `matchfield-app` |
| Health/metrics base | `spring-boot-starter-actuator` is declared in `matchfield-app` |
| Tests | JUnit Jupiter dependency in `matchfield-app`; an application context test exists |
| Localization | Spring message resources `messages.properties` and `messages_en.properties` exist |
| IDs | `common` declares `IdGenerator` and `@SnowflakeGenerated`; the Hibernate adapter obtains the Spring `IdGenerator` bean. Each entity declares its own ID field and uses this annotation only when choosing Snowflake. The algorithm uses 41 timestamp bits, 10 worker bits, and 12 sequence bits; fixed epoch `2026-01-01T00:00:00Z`; clock rollback fails fast; sequence rollover waits for the next millisecond. Worker ID comes from `SNOWFLAKE_WORKER_ID`, defaulting to `0` for local single-instance development. |
| Frontend | `web/` exists, but no package manifest or source files are currently present |
| Database runtime | The app declares the PostgreSQL JDBC driver, Flyway starter, and Flyway PostgreSQL module; `application.yml` configures an environment-driven datasource, JPA is available transitively through `matchfield-common`, and Hibernate uses `validate`. Identity V1 is at `classpath:db/migration`; execution against a real DB is not verified yet |
| CI/CD | `.github/` has no workflow files in the current repository |
| External services | R2 and Resend are product plans; no verified adapters/configuration are currently present |

### Target stack proposed for the product

| Area | Target | Status/notes |
|---|---|---|
| Backend | Java 25, Spring Boot 4.2.1, Maven modular monolith | Base is already represented in POMs; domain implementations are mostly skeletons |
| API | JSON REST over Spring MVC | Keep calls between modules in-process; do not use HTTP between modules in the same application |
| Frontend | React + TypeScript + Vite | Product direction; not set up in `web/` yet |
| Database | PostgreSQL 17 + PostGIS | Logical target documented in `database.md`; datasource and JDBC driver are configured, but no PostGIS setup is wired yet |
| Migrations | Flyway runs migrations at application startup | The starter and PostgreSQL module are declared in `matchfield-app`; identity V1 is at `matchfield-app/src/main/resources/db/migration`. Versions share one application-wide stream; execution against a real DB is not verified yet |
| Persistence | Spring Data JPA/Hibernate for normal aggregate persistence, with explicit SQL/JDBC for spatial queries, locking, or specialized reports | Recommendation, not current implementation; keep repositories inside the owning module |
| Authentication | Spring Security with short-lived JWT access tokens | Target only; JWT identifies the principal. Resolve mutable club/team permissions on the server |
| Authorization | Scoped RBAC (`SYSTEM`, `CLUB`, `TEAM`) with role-permission grants in PostgreSQL | Logical schema is in `database.md`; cache invalidation required if grants are cached |
| IDs | Project-owned Snowflake generator in `matchfield-infrastructure`, through the contract and Hibernate annotation in `common` | Each entity owns its ID mapping and uses `@SnowflakeGenerated` only when choosing Snowflake. `BaseEntity` does not impose an ID type. Each instance needs a unique worker ID before running multiple instances; automatic worker leases are not implemented. |
| Object storage | Cloudflare R2 through an S3-compatible adapter | Target only; store object key/metadata in PostgreSQL, never depend on an expiring URL as the canonical reference |
| Email | Resend adapter | Target only; use notification/outbox flow and idempotent retries |
| Notifications | Transactional outbox + in-app inbox + email/push delivery | Schema is proposed; no broker is currently selected. Do not add Kafka/RabbitMQ/Redis without a concrete need |
| Cache/rate limiting | Redis is optional infrastructure, not a current dependency | Start without it. Add Redis when multiple app instances need shared cache or distributed rate limits; PostgreSQL remains the source of truth |
| Secret management | CI secret store + deployment platform's secret manager/environment injection | Vault is not required initially. Reconsider for dynamic credentials, centralized rotation/audit, or multiple independently deployed services |
| CI quality checks | GitHub Actions: Maven verify, frontend lint/typecheck/test, React Doctor, Knip, and Sonar analysis | Six manual-only scaffold workflows exist; no CI/security/release/deployment checks are configured yet |

## 3. High-level system architecture

The target is one deployable backend process containing feature modules. The browser talks to the backend through REST. Feature modules communicate through Java contracts or domain events, not internal HTTP calls.

```mermaid
flowchart LR
  Browser[Browser / React + TypeScript]
  App[matchfield-app\nSpring Boot executable]
  Catalog[catalog]
  Identity[identity]
  User[user]
  Community[community]
  Activity[activity]
  Matchmaking[matchmaking]
  Competition[competition]
  Billing[billing]
  Trust[trust]
  Notification[notification]
  Admin[admin]
  Infra[infrastructure]
  DB[(PostgreSQL + PostGIS\nplanned)]
  Redis[(Redis\noptional: cache/rate limits)]
  R2[(Cloudflare R2\nplanned)]
  Resend[Resend\nplanned]

  Browser -->|HTTPS / JSON| App
  App --> Catalog
  App --> Identity
  App --> User
  App --> Community
  App --> Activity
  App --> Matchmaking
  App --> Competition
  App --> Billing
  App --> Trust
  App --> Notification
  App --> Admin
  App --> Infra
  Catalog -. module persistence .-> DB
  Identity -. module persistence .-> DB
  Community -. module persistence .-> DB
  Activity -. module persistence .-> DB
  Notification -. outbox/inbox .-> DB
  App -. optional shared cache/rate limits .-> Redis
  Infra -. technical adapters .-> R2
  Notification -. email delivery .-> Resend
```

Solid module calls are synchronous and in-process. A module may publish an event when asynchronous work is appropriate, such as notification delivery. The database is shared by the modular monolith, while each module owns its tables and persistence code.

## 4. Backend module architecture

### Runtime/composition

- `matchfield-app` contains `com.matchfield.MatchfieldApplication` and is the executable Spring Boot module.
- The app POM depends on the feature modules and infrastructure so Spring can compose them into one process.
- Keep the app limited to bootstrap and application-level wiring. Controllers and use cases should stay with their owning feature module.

### Feature module internals

Use light hexagonal/DDD structure where it helps the domain. A feature module can grow into this shape without creating empty packages for every layer on day one:

```text
com.matchfield.<module>
├── api/                         # stable contracts other Maven modules may use
└── internal/
    ├── adapter/in/web/          # REST controllers and request/response mapping
    ├── application/             # use cases and transaction orchestration
    ├── domain/                  # business rules, aggregates, value objects
    └── adapter/out/             # persistence and external-service adapters
```

- `api` is the module's public Java contract; it is not the same thing as the HTTP API.
- Other modules may import `api` only. Do not import another module's `internal` types, repositories, or persistence entities.
- Put entities, aggregates, and value objects inside the domain that owns their invariants. Do not turn every table into a rich aggregate automatically.
- Keep persistence entities internal and map them to API/use-case types at boundaries.
- `common` contains only small shared concepts with no feature ownership. `infrastructure` implements technical concerns and adapters, not sports/community business rules.

### Detailed example: `matchfield-activity`

This is a proposed shape for a feature module, not a claim that these classes/folders already exist. The current activity module has only `api/package-info.java` and `internal/package-info.java`. Add folders when a real use case needs them; optional adapters should not be created empty.

```text
matchfield-activity/
├── pom.xml
└── src/
    ├── main/
    │   ├── java/com/matchfield/activity/
    │   │   ├── api/                              # public Java API for other modules
    │   │   │   ├── ActivityModuleApi.java
    │   │   │   └── contract/
    │   │   │       ├── CreateActivityCommand.java
    │   │   │       └── ActivitySummary.java
    │   │   └── internal/                         # private implementation
    │   │       ├── adapter/
    │   │       │   ├── in/web/
    │   │       │   │   ├── ActivityController.java
    │   │       │   │   ├── request/CreateActivityRequest.java
    │   │       │   │   └── response/ActivityResponse.java
    │   │       │   └── out/persistence/
    │   │       │       ├── ActivityPersistenceAdapter.java
    │   │       │       ├── ActivityJpaEntity.java
    │   │       │       ├── SpringDataActivityRepository.java
    │   │       │       └── ActivityEntityMapper.java
    │   │       ├── application/
    │   │       │   ├── usecase/CreateActivityService.java
    │   │       │   └── port/out/ActivityStore.java
    │   │       ├── domain/
    │   │       │   ├── model/Activity.java
    │   │       │   ├── model/ActivityId.java
    │   │       │   ├── model/ActivityStatus.java
    │   │       │   ├── policy/ActivityCapacityPolicy.java
    │   │       │   └── event/ActivityCreated.java
    │   │       └── config/ActivityModuleConfiguration.java
    │   └── resources/
    └── test/
        ├── java/com/matchfield/activity/
        │   ├── internal/domain/
        │   ├── internal/application/
        │   └── internal/adapter/
        └── resources/
```

| Folder | Responsibility and rules |
|---|---|
| `api/` | Stable public Java contracts consumed by other Maven modules. Expose commands, query results, and explicitly agreed integration events; never expose JPA entities, repositories, or internal services. This is not the external HTTP API. |
| `internal/` | All implementation details. Other modules must not compile against anything under this package. |
| `internal/adapter/in/web/` | HTTP controllers and HTTP request/response DTOs. Validate transport shape, map to an application command, invoke a use case, and map its result to a response. No business rule or database query here. |
| `internal/application/usecase/` | Coordinates one application action, authorization/context checks, transaction boundary, domain behavior, and outbound ports. Use-case names express intent. |
| `internal/application/port/out/` | Interfaces required by the use case, such as `ActivityStore`. These are contracts owned by this module; implementations live under outbound adapters. |
| `internal/domain/model/` | Aggregate roots, entities, value objects and state types that protect activity invariants. Keep them independent of Spring MVC and persistence APIs where practical. |
| `internal/domain/policy/` | Reusable domain decisions spanning more than one model, such as capacity rules. Put a rule on the aggregate instead when it is local to that aggregate. |
| `internal/domain/event/` | Internal facts raised by domain behavior. Only publish a separate stable integration event through an agreed module API/outbox contract when another module needs it. |
| `internal/adapter/out/persistence/` | ORM entities, Spring Data repository, mapper, and adapter implementing `ActivityStore`. This folder is optional until persistence is introduced. |
| `internal/adapter/out/<integration>/` | Adapter for an external provider if this module owns that integration. Prefer a public API or outbox for another Matchfield module instead of importing its internals. |
| `internal/config/` | Module-specific bean/configuration only when needed. Application-wide runtime wiring belongs to `matchfield-app` or infrastructure. |
| `src/main/resources/` | Module-owned non-code resources. SQL migrations are managed centrally in `matchfield-app/src/main/resources/db/migration`; each migration still identifies its owning schema/module and uses one application-wide version stream. |
| `src/test/java/` | Tests mirroring main packages: domain tests, use-case tests, then adapter/integration tests where useful. |
| `src/test/resources/` | Test-only configuration and fixtures; never production secrets. |

### Folder-to-folder request flow

The HTTP adapter maps transport data to a command. The use case calls the domain and its outbound port. At runtime, dependency injection supplies a persistence adapter that implements that port.

```mermaid
flowchart LR
  Client[HTTP client] --> Controller[internal/adapter/in/web]
  Controller --> UseCase[internal/application/usecase]
  UseCase --> Domain[internal/domain/model and policy]
  UseCase --> StorePort[internal/application/port/out]
  StoreAdapter[internal/adapter/out/persistence] -. implements .-> StorePort
  StoreAdapter --> SpringData[Spring Data repository]
  SpringData --> DB[(PostgreSQL)]
  UseCase --> Result[application result]
  Result --> Controller
  Controller --> Client
```

Compile-time direction is inward: web/persistence adapters depend on application/domain contracts; application depends on domain and its own outbound ports; domain depends on neither Spring nor adapters. Runtime calls reach the adapter through the port.

### Cross-module folder flow

```mermaid
sequenceDiagram
  participant A as matchmaking/internal/application
  participant BApi as community/api
  participant BApp as community/internal/application
  participant BDomain as community/internal/domain
  participant BStore as community/internal/application/port/out
  participant BAdapter as community/internal/adapter/out/persistence

  A->>BApi: Call public team query/command contract
  BApi->>BApp: Delegate to community use case
  BApp->>BDomain: Apply team membership rules
  BApp->>BStore: Load/save through owned port
  BAdapter->>BStore: Implements port at runtime
```

`matchfield-matchmaking` may depend on `matchfield-community`'s Maven artifact and import `community.api`; it must not import `community.internal`. Module-to-module calls are in-process, not HTTP. For asynchronous notifications, write an outbox event in the owning module's transaction and let notification consume the agreed event contract.

### Verified Maven module dependencies

Arrows below mean Maven dependencies currently declared in module POMs. The app depends on all listed modules as composition root.

```mermaid
flowchart BT
  Infrastructure --> Common
  User --> Catalog
  Community --> Catalog
  Activity --> Common
  Activity --> Community
  Activity --> Catalog
  Matchmaking --> Common
  Matchmaking --> Community
  Matchmaking --> Catalog
  Matchmaking --> Activity
  Competition --> Catalog
  Competition --> Activity
  Billing --> Activity
  Trust --> Community
  Trust --> Activity
  Admin --> Identity
  Admin --> Trust
  App[matchfield-app] --> Common
  App --> Infrastructure
  App --> Catalog
  App --> Identity
  App --> User
  App --> Community
  App --> Activity
  App --> Matchmaking
  App --> Competition
  App --> Billing
  App --> Trust
  App --> Notification
  App --> Admin
```

Before changing this graph, inspect the module POMs. If a module needs information owned by another module, use a deliberate public contract or event rather than reaching into its implementation.

## 5. Request and authorization flow

```mermaid
sequenceDiagram
  participant Client
  participant Filter as JWT filter
  participant Controller as Feature controller
  participant UseCase as Feature use case
  participant Authz as Authorization service
  participant DB as PostgreSQL

  Client->>Filter: HTTP request + access token
  Filter->>Filter: Verify signature, issuer, audience, expiry
  Filter->>Controller: Authentication principal (user ID)
  Controller->>UseCase: Call use case with resource ID
  UseCase->>Authz: Require permission + target scope
  Authz->>DB: Resolve active membership and role-permission grant
  DB-->>Authz: Allow/deny data
  Authz-->>UseCase: Decision
  UseCase-->>Client: Response or 403
```

- JWT carries identity/session claims, not a long-lived copy of every team and club permission.
- For `TEAM` actions, resolve the team from persisted data and check that user's active membership in that exact team. Apply the corresponding rule for `CLUB` and `SYSTEM` scopes.
- Role-permission mappings are global per role type. A `TEAM/CAPTAIN` grant applies to all teams where that user has an active captain membership.
- `role_permission` has scope-aware composite foreign keys. User/team/club role assignment also uses fixed scope discriminators so the database prevents cross-scope role assignment.
- Deny by default. UI permission checks only shape the interface; backend authorization is authoritative.
- If role-permission maps are cached, audit changes and publish an invalidation event so all instances refresh their cache.

## 6. Data and integration boundaries

- Module-owned tables are documented in `database.md`. That document remains a logical proposal until migrations and persistence code exist.
- Use PostgreSQL/PostGIS for persistence and nearby search. Keep `ST_DWithin` queries and spatial indexes inside the catalog/community/search owning module.
- Use Snowflake `BIGINT` IDs where designed and JSON string IDs for frontend clients.
- Store instants as `TIMESTAMPTZ` in UTC and money as integer VND minor units.
- R2 stores binary files; PostgreSQL stores owner, purpose, object key, content type, size, checksum, and lifecycle state.
- Resend and push delivery happen asynchronously from notification/outbox work. Domain modules should not call email providers directly.
- Use explicit module-owned ports for external services. Do not leak provider SDK types into public module APIs.

### Redis decision

Redis is not required for the first implementation. A request that needs scoped authorization can use an indexed PostgreSQL membership/permission query; the role-permission matrix is small enough to keep in process if measurement justifies caching.

Add Redis when one or more of these needs are real:

- Multiple backend instances need a shared cache or coordinated invalidation for role-permission changes.
- Login, Match Now redemption, or other abuse-sensitive endpoints need distributed rate limiting across instances.
- The product adds high-volume ephemeral data such as presence or short-lived coordination state.

Keep PostgreSQL authoritative for role assignments, permission grants, Match Now redemption state, outbox/inbox, and other durable business data. Redis may accelerate reads or coordinate limits; Redis loss must not silently erase durable Match Now state or notifications. If permission grants are cached, define bounded staleness and an invalidation/version strategy before enabling the cache.

## 7. Frontend and quality architecture

The frontend directory is currently empty. The intended web stack is React + TypeScript + Vite, with a small API client layer and feature-oriented UI folders once the frontend is initialized.

Suggested quality stages for the future GitHub Actions workflow:

1. Backend: Maven compile/test/verify for changed modules and the app integration module.
2. Frontend: install from lockfile, ESLint, TypeScript typecheck, unit tests, React Doctor, and Knip.
3. Static analysis: Sonar analysis with project-specific quality gate and coverage input.
4. Build artifacts only after the checks above pass.

The workflow files under `.github/workflows/` are manual-only placeholders. No checks or deployment steps are configured. The frontend toolchain is not installed; avoid inventing package scripts in CI before those scripts exist.

## 8. Decisions still open

- Verify identity V1 against local PostgreSQL/PostGIS; decide later whether production should run migrations as a separate deployment step.
- Assign a unique worker ID to every instance before running multiple instances; dynamic worker leases/heartbeat/fencing are not implemented.
- Decide the persistence pattern per module and how PostGIS queries are implemented.
- Define which activity/result events are emitted and their transactional outbox contracts.
- Finalize match confirmation, dispute, privacy, account erasure, and evidence-retention policies.
- Decide deployment/runtime platform and secret-management approach. R2 and Resend credentials must be injected through environment/secret management, never committed.
- Initialize the web toolchain, lockfile, scripts, and frontend test approach before adding CI checks for them.
