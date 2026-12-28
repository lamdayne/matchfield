# Matchfield — tech stack và kiến trúc

Tài liệu phân biệt **trạng thái đã xác minh trong repo** với **kiến trúc đích**. Agent không được mô tả công nghệ dự kiến như thể đã triển khai.

## 1. Bối cảnh sản phẩm

Matchfield là nền tảng đa môn thể thao giúp người chơi tìm đội/đối thủ gần mình và tổ chức trận. Các domain chính gồm tài khoản/hồ sơ, câu lạc bộ/đội, kèo và điểm danh, matchmaking, giải đấu/kết quả, chi phí, uy tín, thông báo và kiểm duyệt.

## 2. Tech stack

### Đã có trong repository

| Khu vực | Trạng thái hiện tại |
|---|---|
| Ngôn ngữ backend | Java 25 (`maven.compiler.release`) |
| Framework backend | Spring Boot dependency management 4.2.1 |
| Build | Maven parent project, version `1.0-SNAPSHOT`; parent quản lý compiler plugin 3.16.0 và Surefire 3.6.1 |
| HTTP | `spring-boot-starter-webmvc` được khai báo trong `matchfield-app` |
| Health/metrics nền tảng | `spring-boot-starter-actuator` được khai báo trong `matchfield-app` |
| Test | Có JUnit Jupiter trong `matchfield-app` và một application context test |
| Đa ngôn ngữ | Đã có `messages.properties` và `messages_en.properties` |
| ID | `common` khai báo `IdGenerator` và `@SnowflakeGenerated`; Hibernate adapter lấy bean `IdGenerator` từ Spring. Mỗi entity tự khai báo trường ID; field nào dùng Snowflake thì gắn annotation này. Thuật toán dùng 41 bit timestamp, 10 bit worker, 12 bit sequence; epoch cố định `2026-01-01T00:00:00Z`; đồng hồ lùi thì fail-fast, sequence tràn thì chờ mili giây kế tiếp. Worker ID lấy từ `SNOWFLAKE_WORKER_ID`, mặc định `0` cho local single-instance. |
| Frontend | Có thư mục `web/` nhưng chưa có package manifest hoặc source |
| Database runtime | App khai báo PostgreSQL JDBC driver, Flyway starter và Flyway PostgreSQL module; `application.yml` cấu hình datasource qua biến môi trường, JPA được kéo theo từ `matchfield-common`, Hibernate dùng `validate`. SQL V1 identity ở `classpath:db/migration`; chưa xác minh chạy với DB thật |
| CI/CD | Chưa có workflow file trong `.github/` |
| Dịch vụ ngoài | R2 và Resend là định hướng sản phẩm; chưa xác minh có adapter/configuration trong code |

### Tech stack đích đề xuất

| Khu vực | Đích | Trạng thái/ghi chú |
|---|---|---|
| Backend | Java 25, Spring Boot 4.2.1, Maven modular monolith | Nền tảng đã có trong POM; domain implementation phần lớn còn là skeleton |
| API | JSON REST trên Spring MVC | Gọi giữa module nên là in-process, không dùng HTTP giữa các module trong cùng app |
| Frontend | React + TypeScript + Vite | Định hướng sản phẩm; `web/` chưa khởi tạo |
| Database | PostgreSQL 17 + PostGIS | Logical design trong `database.md`; datasource và JDBC driver đã cấu hình, nhưng PostGIS chưa được nối |
| Migration | Flyway chạy migration khi app khởi động | Starter và PostgreSQL module đã có trong `matchfield-app`; V1 identity nằm tại `matchfield-app/src/main/resources/db/migration`. Version dùng chung toàn ứng dụng; chưa xác minh chạy trên DB thật |
| Persistence | Khuyến nghị Spring Data JPA/Hibernate cho persistence thông thường; SQL/JDBC tường minh cho spatial query, locking hoặc report đặc thù | Đề xuất, chưa triển khai; repository thuộc module sở hữu bảng |
| Authentication | Spring Security với JWT access token ngắn hạn | Đích, chưa có dependency; JWT định danh principal, quyền động được resolve phía server |
| Authorization | Scoped RBAC `SYSTEM`, `CLUB`, `TEAM`, grant trong PostgreSQL | Logical schema ở `database.md`; nếu cache grant thì cần invalidation |
| ID | Snowflake generator do dự án tự triển khai trong `matchfield-infrastructure`, qua contract và annotation Hibernate trong `common` | Mỗi entity sở hữu mapping ID của mình và chỉ dùng `@SnowflakeGenerated` khi chọn Snowflake. `BaseEntity` không áp đặt loại ID. Cần cấp worker ID duy nhất cho từng instance trước khi chạy nhiều instance; chưa có worker lease tự động. |
| File storage | Cloudflare R2 qua adapter tương thích S3 | Đích; DB giữ object key/metadata, không lấy URL ký hết hạn làm định danh chuẩn |
| Email | Adapter Resend | Đích; gửi qua notification/outbox và retry idempotent |
| Notification | Transactional outbox + in-app inbox + email/push | Schema đề xuất; chưa chọn message broker. Chưa thêm Kafka/RabbitMQ/Redis nếu chưa có nhu cầu cụ thể |
| Cache/rate limit | Redis là hạ tầng tùy chọn, chưa là dependency hiện tại | Bắt đầu không cần; thêm khi nhiều instance cần cache dùng chung hoặc rate limit phân tán; PostgreSQL vẫn là nguồn dữ liệu chuẩn |
| Quản lý secret | Secret store của CI + secret manager/environment injection của nền tảng deploy | Chưa cần Vault lúc đầu. Xem xét lại khi cần credential động, rotation/audit tập trung hoặc nhiều service deploy độc lập |
| CI quality | GitHub Actions: Maven verify, frontend lint/typecheck/test, React Doctor, Knip và Sonar analysis | Đã có sáu workflow scaffold chỉ chạy thủ công; chưa cấu hình CI/security/release/deploy checks |

## 3. Kiến trúc toàn hệ thống

Đích là một backend deployable duy nhất chứa các feature module. Browser gọi REST đến backend. Các module gọi nhau qua Java contract hoặc domain event, không gọi HTTP nội bộ.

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
  Catalog -. persistence .-> DB
  Identity -. persistence .-> DB
  Community -. persistence .-> DB
  Activity -. persistence .-> DB
  Notification -. outbox/inbox .-> DB
  App -. optional shared cache/rate limits .-> Redis
  Infra -. technical adapter .-> R2
  Notification -. email delivery .-> Resend
```

Lời gọi giữa module là đồng bộ, in-process. Dùng event khi cần xử lý bất đồng bộ, ví dụ gửi thông báo. Modular monolith dùng chung database, nhưng mỗi module sở hữu bảng và persistence code của mình.

## 4. Kiến trúc backend

### Runtime/composition

- `matchfield-app` có `com.matchfield.MatchfieldApplication` và là Spring Boot executable module.
- POM của app phụ thuộc các feature module và infrastructure để compose thành một process.
- App chỉ bootstrap/wire module; controller và use case thuộc module nghiệp vụ sở hữu chúng.

### Bên trong feature module

Dùng hexagonal/DDD vừa đủ khi nó giúp diễn tả domain. Module có thể phát triển theo cấu trúc sau mà không cần tạo package trống từ đầu:

```text
com.matchfield.<module>
├── api/                         # contract ổn định cho module Maven khác
└── internal/
    ├── adapter/in/web/          # REST controller, request/response mapping
    ├── application/             # use case và transaction orchestration
    ├── domain/                  # business rule, aggregate, value object
    └── adapter/out/             # persistence và external-service adapter
```

- `api` là public Java contract của module, không đồng nghĩa với HTTP API.
- Module khác chỉ import `api`, không import type/repository/entity trong `internal`.
- Entity, aggregate, value object ở domain sở hữu invariant; không biến mọi table thành rich aggregate.
- Persistence entity ở internal và được map tại boundary.
- `common` chỉ chứa khái niệm dùng chung thực sự, không thuộc một feature. `infrastructure` triển khai kỹ thuật/adapters, không chứa business rule thể thao/cộng đồng.

### Ví dụ chi tiết: `matchfield-activity`

Đây là cấu trúc đề xuất cho một feature module, không phải khẳng định các class/folder này đã có. Module activity hiện mới có `api/package-info.java` và `internal/package-info.java`. Chỉ tạo folder khi use case thật sự cần; không tạo adapter trống.

```text
matchfield-activity/
├── pom.xml
└── src/
    ├── main/
    │   ├── java/com/matchfield/activity/
    │   │   ├── api/                              # public Java API cho module khác
    │   │   │   ├── ActivityModuleApi.java
    │   │   │   └── contract/
    │   │   │       ├── CreateActivityCommand.java
    │   │   │       └── ActivitySummary.java
    │   │   └── internal/                         # implementation private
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

| Folder | Chức năng và quy tắc |
|---|---|
| `api/` | Public Java contract ổn định cho Maven module khác dùng. Expose command, query result, integration event đã thống nhất; không expose JPA entity, repository hoặc internal service. Đây không phải HTTP API bên ngoài. |
| `internal/` | Toàn bộ implementation. Module khác không được compile phụ thuộc type nằm trong package này. |
| `internal/adapter/in/web/` | HTTP controller và request/response DTO. Validate transport shape, map sang application command, gọi use case và map kết quả ra response. Không đặt business rule hay query DB ở đây. |
| `internal/application/usecase/` | Điều phối một application action, authorization/context check, transaction boundary, domain behavior và outbound port. Tên use case diễn tả intent. |
| `internal/application/port/out/` | Interface mà use case cần, ví dụ `ActivityStore`. Đây là contract do module sở hữu; implementation nằm ở outbound adapter. |
| `internal/domain/model/` | Aggregate root, entity, value object và state type bảo vệ invariant activity. Khi phù hợp, giữ độc lập Spring MVC và persistence API. |
| `internal/domain/policy/` | Domain decision dùng qua nhiều model, ví dụ capacity. Nếu rule chỉ thuộc một aggregate thì đặt tại aggregate đó. |
| `internal/domain/event/` | Fact nội bộ do domain phát sinh. Chỉ tạo integration event ổn định qua module API/outbox contract khi module khác thật sự cần. |
| `internal/adapter/out/persistence/` | ORM entity, Spring Data repository, mapper và adapter implement `ActivityStore`. Folder này chưa cần cho đến khi có persistence. |
| `internal/adapter/out/<integration>/` | Adapter provider ngoài nếu module này sở hữu tích hợp đó. Với module Matchfield khác, ưu tiên public API/outbox thay vì import internal. |
| `internal/config/` | Bean/config riêng module khi cần. Runtime wiring toàn app thuộc `matchfield-app` hoặc infrastructure. |
| `src/main/resources/` | Resource non-code thuộc module. SQL migration được quản lý tập trung tại `matchfield-app/src/main/resources/db/migration`; nội dung mỗi migration vẫn ghi rõ schema/module sở hữu và version là một dải chung toàn ứng dụng. |
| `src/test/java/` | Test mirror package main: domain test, use-case test, rồi adapter/integration test khi hữu ích. |
| `src/test/resources/` | Test-only config/fixture; không chứa production secret. |

### Luồng request giữa các folder

HTTP adapter map transport data thành command. Use case gọi domain và outbound port. Khi chạy, dependency injection cung cấp persistence adapter implement port đó.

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

Compile-time dependency đi vào trong: web/persistence adapter phụ thuộc application/domain contract; application phụ thuộc domain và outbound port do chính module sở hữu; domain không phụ thuộc Spring hay adapter. Khi chạy, lời gọi tới adapter đi qua port.

### Luồng folder giữa các module

```mermaid
sequenceDiagram
  participant A as matchmaking/internal/application
  participant BApi as community/api
  participant BApp as community/internal/application
  participant BDomain as community/internal/domain
  participant BStore as community/internal/application/port/out
  participant BAdapter as community/internal/adapter/out/persistence

  A->>BApi: Gọi public team query/command contract
  BApi->>BApp: Chuyển tiếp tới community use case
  BApp->>BDomain: Áp dụng rule membership của đội
  BApp->>BStore: Đọc/ghi qua port do module sở hữu
  BAdapter->>BStore: Runtime adapter implement port
```

`matchfield-matchmaking` có thể phụ thuộc Maven artifact của `matchfield-community` và import `community.api`; không import `community.internal`. Gọi giữa module là in-process, không dùng HTTP. Với notification bất đồng bộ, ghi outbox event trong transaction của module sở hữu rồi để notification consume event contract đã thống nhất.

### Dependency Maven hiện có

Các mũi tên dưới đây là dependency đang khai báo trong POM. App phụ thuộc toàn bộ module đã liệt kê để làm composition root.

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

Đọc POM trước khi thay graph. Nếu module cần dữ liệu do module khác sở hữu, dùng public contract hoặc event thay vì chạm vào implementation.

## 5. Request và authorization flow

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

- JWT mang identity/session claim, không mang snapshot dài hạn của mọi quyền team/club.
- Với thao tác `TEAM`, resolve team từ dữ liệu server và kiểm tra active membership đúng team. Làm tương tự cho `CLUB` và `SYSTEM`.
- Mapping role-permission áp dụng theo role type trên toàn hệ thống. Grant cho `TEAM/CAPTAIN` áp dụng ở mọi đội nơi user có membership captain đang hoạt động.
- `role_permission` có composite FK theo scope. Assignment system/club/team cũng có scope discriminator cố định để DB ngăn gán role sai scope.
- Deny by default. UI chỉ ẩn/hiện chức năng; backend là nơi quyết định cuối.
- Nếu cache role-permission, audit thay đổi và phát event invalidation để mọi instance refresh cache.

## 6. Ranh giới dữ liệu và tích hợp

- Bảng do module sở hữu được ghi trong `database.md`. Tài liệu chỉ là logical proposal cho đến khi có migration và persistence code.
- Dùng PostgreSQL/PostGIS cho persistence và tìm gần đây. Spatial query/index thuộc module sở hữu use case tìm kiếm.
- ID Snowflake dùng `BIGINT`; API trả ID dạng JSON string cho frontend.
- Persist thời điểm bằng UTC `TIMESTAMPTZ`, tiền bằng VND integer minor unit.
- R2 giữ binary file; PostgreSQL lưu owner, purpose, object key, content type, size, checksum, lifecycle.
- Resend/push gửi bất đồng bộ từ notification/outbox. Domain module không gọi provider trực tiếp.
- Dùng port thuộc module sở hữu cho external service; không rò provider SDK type qua public API.

### Quyết định về Redis

Redis chưa cần cho implementation đầu. Authorization có thể dùng indexed query tới membership/permission trong PostgreSQL; role-permission matrix nhỏ nên chỉ cache trong process khi đo đạc cho thấy cần.

Thêm Redis khi có nhu cầu thật:

- Nhiều backend instance cần cache dùng chung hoặc phối hợp invalidation.
- Login, Match Now redemption hoặc endpoint nhạy cảm với abuse cần distributed rate limit.
- Sản phẩm có dữ liệu tạm thời khối lượng lớn như presence/coordination state.

PostgreSQL vẫn authoritative cho assignment/permission, Match Now redemption, outbox/inbox và business data bền vững. Redis có thể tăng tốc hoặc phối hợp rate limit; Redis mất không được làm mất dữ liệu Match Now/notification. Nếu cache permission, cần xác định giới hạn stale và invalidation/version strategy.

## 7. Frontend và quality architecture

Thư mục frontend hiện trống. Stack web dự kiến là React + TypeScript + Vite, có API client nhỏ và UI tổ chức theo feature sau khi khởi tạo.

Các stage CI đề xuất:

1. Backend: Maven compile/test/verify cho module thay đổi và app integration.
2. Frontend: cài từ lockfile, ESLint, TypeScript typecheck, unit test, React Doctor và Knip.
3. Static analysis: Sonar với quality gate và coverage phù hợp project.
4. Chỉ build artifact khi các check trước đó pass.

Các file workflow trong `.github/workflows/` hiện chỉ là placeholder chạy thủ công, chưa cấu hình check hoặc deploy. Frontend toolchain chưa được cài; không tạo CI script gọi package command chưa tồn tại.

## 8. Quyết định còn mở

- Xác minh migration V1 trên PostgreSQL/PostGIS local; quyết định sau này có tách migration thành bước deploy riêng khi chạy production hay không.
- Cấp worker ID duy nhất cho từng instance khi triển khai nhiều instance; dynamic lease/heartbeat/fencing chưa được triển khai.
- Chốt persistence pattern theo module và cách triển khai PostGIS query.
- Chốt domain event/outbox contract.
- Hoàn thiện policy xác nhận trận, tranh chấp, riêng tư, xóa tài khoản và retention evidence.
- Chọn nền tảng deploy/runtime và quản lý secrets. Credential R2/Resend phải được inject qua environment/secret manager, không commit.
- Khởi tạo web toolchain, lockfile, scripts và test approach trước khi thêm frontend CI.
