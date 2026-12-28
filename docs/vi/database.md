# Matchfield — thiết kế cơ sở dữ liệu

> Bản thiết kế logic cho modular monolith Java/Maven. App đã khai báo Flyway starter và module PostgreSQL; SQL V1 identity được quản lý tập trung tại `matchfield-app/src/main/resources/db/migration`. Chưa xác minh migration chạy trên DB thật; các module còn lại vẫn là thiết kế logic.

## 1. Mục tiêu và giả định

- PostgreSQL 17, bật PostGIS cho tìm kiếm sân/đội theo vị trí.
- `BIGINT` Snowflake do ứng dụng sinh cho khóa chính. API JSON trả ID dạng chuỗi để tránh mất độ chính xác ở JavaScript.
- Lưu thời điểm dưới dạng `TIMESTAMPTZ` theo UTC; lưu ngôn ngữ bằng `VARCHAR(5)` (`vi`, `en`).
- Một tài khoản có thể tham gia nhiều đội. Một đội thuộc tối đa một câu lạc bộ; đội độc lập có `club_id = NULL`.
- Mô hình trận đấu có một hoặc hai `activity_side`: hoạt động tập luyện có thể chỉ có một bên, giao hữu có hai bên.
- Chỉ trận đã hoàn thành và xác nhận mới mở quyền review/ghi nhận uy tín.
- Tiền lưu bằng `BIGINT` đơn vị VND; không dùng số thực cho tiền.
- Ảnh/tệp nằm trong Cloudflare R2. PostgreSQL chỉ giữ object key và metadata, không giữ binary hay URL ký có thời hạn.
- Dùng chuỗi `VARCHAR` kèm `CHECK` cho trạng thái nghiệp vụ để migration thêm trạng thái dễ kiểm soát. Chỉ dùng PostgreSQL enum khi danh sách thực sự ổn định.
- FK giữa bảng vẫn được dùng để giữ toàn vẹn dữ liệu. Ranh giới module nằm ở code/API của module, không phải cấm FK trong cùng database.

## 2. Schema PostgreSQL và module sở hữu

| Schema | Maven module | Chức năng |
|---|---|---|
| `identity` | `matchfield-identity` | Tài khoản đăng nhập, định danh ngoài, catalog role/permission và RBAC theo scope |
| `user_data` | `matchfield-user` | Hồ sơ người dùng, sở thích thể thao, metadata tệp R2 |
| `catalog` | `matchfield-catalog` | Môn thể thao, format thi đấu, địa điểm/sân |
| `community` | `matchfield-community` | Câu lạc bộ, phân khu, đội, thành viên và quyền trong phạm vi đội/CLB |
| `activity` | `matchfield-activity` | Kèo/hoạt động, hai bên, lời mời, RSVP, điểm danh và lịch bận |
| `matchmaking` | `matchfield-matchmaking` | Tìm đối thủ, challenge, đề xuất lịch và mã Match Now |
| `competition` | `matchfield-competition` | Giải đấu, fixture/trận và bản nộp kết quả |
| `billing` | `matchfield-billing` | Chi phí trận, phần phải trả và thanh toán đối soát |
| `trust` | `matchfield-trust` | Xác nhận trận, review, phản hồi thành viên, uy tín và tranh chấp |
| `notification` | `matchfield-notification` | Transactional outbox, inbox, thiết bị push, tùy chọn nhận tin |
| `admin` | `matchfield-admin` | Hồ sơ kiểm duyệt và hành động quản trị |
| `platform` | `matchfield-infrastructure` | Idempotency và lease cấp worker ID cho Snowflake khi cần cấp động |

Tên bảng tài khoản là `users` để tránh trùng từ khóa `USER` của PostgreSQL. Các ORM entity extends `BaseEntity` có các cột dùng chung `created_at`, `updated_at`, `created_by`, `updated_by`, `active`. Hai cột actor là `VARCHAR(100)` theo Java `BaseEntity` và có thể NULL khi thao tác do migration/hệ thống tạo. `active` mặc định TRUE; đặt FALSE để soft delete/ẩn khỏi truy vấn UI thông thường, đặt lại TRUE để khôi phục. `active` chỉ điều khiển ẩn/hiện, không thay thế `status` hay quyết định quyền truy cập. Bảng không extends `BaseEntity` dùng các cột riêng được liệt kê ở từng bảng. Dữ liệu cá nhân cần xóa/ẩn danh vẫn theo policy riêng.

## 3. Quan hệ chính

```mermaid
erDiagram
  USERS ||--|| USER_PROFILE : has
  USERS ||--o{ CLUB_MEMBERSHIP : joins
  CLUB ||--o{ TEAM : contains
  TEAM ||--o{ TEAM_MEMBERSHIP : has
  USERS ||--o{ TEAM_MEMBERSHIP : joins
  SPORT ||--o{ SPORT_FORMAT : defines
  SPORT ||--o{ TEAM : classifies
  ACTIVITY ||--|{ ACTIVITY_SIDE : has
  TEAM ||--o{ ACTIVITY_SIDE : plays
  ACTIVITY ||--o{ RSVP : receives
  USERS ||--o{ RSVP : responds
  ACTIVITY ||--o{ FIXTURE : represents
  FIXTURE ||--o{ RESULT_SUBMISSION : receives
  FIXTURE ||--o{ TEAM_REVIEW : validates
  TEAM ||--o{ TEAM_REVIEW : writes_or_receives
  USERS ||--o{ NOTIFICATION_INBOX : receives
```

## 4. Identity và RBAC (`identity`)

Role type được định nghĩa cố định bằng migration/seed; system admin cấu hình được permission của từng role qua dữ liệu `role_permission`. Các permission code vẫn do backend định nghĩa để không cho admin tạo quyền mà code chưa biết thực thi. Không có kế thừa ngầm giữa system, club và team. Mỗi user có một system role; mỗi membership có một role trong scope đó. Một user có thể là captain ở đội A, member ở đội B và admin ở một CLB khác.

Tên và mô tả role/permission được lưu trực tiếp bằng tiếng Anh trong catalog; `code` mới là giá trị ổn định dùng trong policy.

Role code ban đầu đề xuất:

| Scope | Role code | Quyền dự kiến |
|---|---|---|
| System | `USER` | Dùng các chức năng thông thường của tài khoản |
| System | `MODERATOR` | Xử lý nội dung/case kiểm duyệt toàn hệ thống |
| System | `SYSTEM_ADMIN` | Quản trị hệ thống và cấu hình permission; role này có quyền cố định, không thể tự tắt quyền quản trị |
| Club | `OWNER` | Đổi thiết lập, quản lý thành viên và chuyển quyền sở hữu CLB |
| Club | `ADMIN` | Quản lý thiết lập/thành viên CLB trong phạm vi được policy cho phép |
| Club | `MODERATOR` | Kiểm duyệt hoạt động trong CLB |
| Club | `MEMBER` | Xem và tham gia nội dung CLB theo visibility |
| Team | `OWNER` | Quản lý thiết lập đội, role và chuyển quyền sở hữu đội |
| Team | `CAPTAIN` | Lên kèo, mời đối thủ, quản lý RSVP/điểm danh và gửi kết quả |
| Team | `ASSISTANT_CAPTAIN` | Các thao tác đội được policy cho phép; không được đổi owner |
| Team | `MEMBER` | Xem nội dung đội, RSVP và tham gia hoạt động |

Captain không nhận quyền quản lý CLB vì giữ role của đội trên membership đội. Club admin cũng không tự có quyền quản lý roster/hoạt động của từng đội. Nếu sau này cần CLB quản lý đội, thêm permission cụ thể như `club.team.manage` và kiểm tra membership CLB tường minh.

Trong Java, khai báo enum/constant riêng `SystemRole`, `ClubRole`, `TeamRole` và `PermissionCode`. DB lưu role/permission catalog bằng `VARCHAR`, không dùng PostgreSQL enum. Policy nên kiểm tra đồng thời tài khoản đang `ACTIVE`, membership đúng scope đang `ACTIVE`, rồi lấy mapping role–permission. Ví dụ `team.activity.create` phải kiểm tra membership của chính `team_id` đang tạo kèo; quyền captain ở đội khác không đủ.

### `identity.access_role` — catalog role type

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `scope` | `VARCHAR(16)` | No | `SYSTEM`, `CLUB`, `TEAM`; scope role |
| `code` | `VARCHAR(48)` | No | Code ổn định; unique cùng `scope`, ví dụ `CAPTAIN` |
| `name` | `VARCHAR(120)` | No | Tên role lưu trực tiếp, không dùng translation key |
| `description` | `VARCHAR(500)` | Yes | Mô tả role lưu trực tiếp, không dùng translation key |
| `is_protected` | `BOOLEAN` | No | `TRUE` với `SYSTEM_ADMIN`; UI không cho sửa quyền role này |
| `is_assignable` | `BOOLEAN` | No | Có cho phép gán role này cho user/membership không |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm seed/tạo |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật metadata cuối |

Khai báo `UNIQUE (id, scope)` để các bảng liên quan có thể dùng composite FK kiểm tra scope.

### `identity.permission` — catalog permission code

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `scope` | `VARCHAR(16)` | No | `SYSTEM`, `CLUB`, `TEAM`; chỉ map vào role cùng scope |
| `code` | `VARCHAR(120)` | No | Code unique toàn hệ thống, ví dụ `team.activity.create`; backend dùng code này để authorize |
| `name` | `VARCHAR(120)` | No | Tên quyền lưu trực tiếp, không dùng translation key |
| `description` | `VARCHAR(500)` | No | Mô tả tác động của quyền lưu trực tiếp |
| `is_dangerous` | `BOOLEAN` | No | Đánh dấu quyền nhạy cảm để UI cảnh báo/xác nhận thêm |
| `is_assignable` | `BOOLEAN` | No | Nếu false, permission chỉ được cấp qua seed/release có kiểm soát |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm seed/tạo |

Khai báo `UNIQUE (id, scope)` để các bảng liên quan có thể dùng composite FK kiểm tra scope.

### `identity.role_permission` — permission được bật cho role

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `scope` | `VARCHAR(16)` | No | `SYSTEM`, `CLUB` hoặc `TEAM`; phải khớp scope của role và permission |
| `role_id` | `BIGINT` | No | FK ghép `(role_id, scope)` → `identity.access_role(id, scope)`; một phần composite PK |
| `permission_id` | `BIGINT` | No | FK ghép `(permission_id, scope)` → `identity.permission(id, scope)`; một phần composite PK |
| `granted_by_user_id` | `BIGINT` | Yes | FK → `identity.users.id`; NULL cho mapping được seed bằng migration |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm permission được bật |

PK là `(role_id, permission_id)`. Hai composite FK dùng chung `scope` nên database từ chối mapping role và permission khác scope. Một row nghĩa là role được phép thực hiện permission; thiếu row nghĩa là deny. Khi tắt quyền, xóa mapping và ghi hành động vào `platform.audit_entry` trong cùng transaction.

Ví dụ permission catalog/ma trận mặc định trước khi admin tùy chỉnh:

| Permission code | Scope | Role được cấp mặc định |
|---|---|---|
| `admin.moderation.manage` | SYSTEM | `MODERATOR` |
| `rbac.policy.manage` | SYSTEM | `SYSTEM_ADMIN` (protected, không sửa trong UI) |
| `club.settings.update` | CLUB | `OWNER`, `ADMIN` |
| `club.member.manage` | CLUB | `OWNER`, `ADMIN` |
| `club.activity.moderate` | CLUB | `OWNER`, `ADMIN`, `MODERATOR` |
| `club.team.create` | CLUB | `OWNER`, `ADMIN` |
| `team.settings.update` | TEAM | `OWNER` |
| `team.member.manage` | TEAM | `OWNER`, `CAPTAIN` |
| `team.activity.create` | TEAM | `OWNER`, `CAPTAIN`, `ASSISTANT_CAPTAIN` |
| `team.activity.manage` | TEAM | `OWNER`, `CAPTAIN`, `ASSISTANT_CAPTAIN` |
| `team.challenge.create` | TEAM | `OWNER`, `CAPTAIN` |
| `team.result.submit` | TEAM | `OWNER`, `CAPTAIN`, `ASSISTANT_CAPTAIN` |
| `team.activity.rsvp` | TEAM | `OWNER`, `CAPTAIN`, `ASSISTANT_CAPTAIN`, `MEMBER` |

System admin có thể bật/tắt các mapping trong UI; đây là policy toàn hệ thống theo role type và áp dụng cho mọi CLB/đội. Permission catalog do backend cung cấp, admin không tự tạo action code mới trong DB.

### `identity.users` — tài khoản gốc

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `email` | `VARCHAR(320)` | Yes | Email chuẩn hóa để đăng nhập/nhận tin; nullable nếu login chỉ bằng provider khác |
| `email_normalized` | `VARCHAR(320)` | Yes | Email lowercase/trim dùng unique lookup; unique partial index khi khác NULL |
| `email_verified_at` | `TIMESTAMPTZ` | Yes | Thời điểm xác minh email |
| `phone` | `VARCHAR(16)` | Yes | Số điện thoại dạng E.164; unique partial index nếu dùng đăng nhập bằng số |
| `phone_verified_at` | `TIMESTAMPTZ` | Yes | Thời điểm xác minh số điện thoại |
| `password` | `VARCHAR(255)` | Yes | Hash đã encode bằng Argon2id/bcrypt, không bao giờ lưu plaintext; NULL nếu chỉ đăng nhập OAuth |
| `system_role_id` | `BIGINT` | No | FK ghép với `system_role_scope` → `identity.access_role(id, scope)` |
| `system_role_scope` | `VARCHAR(16)` | No | Mặc định `SYSTEM`; CHECK `system_role_scope = 'SYSTEM'`; cột discriminator để DB bảo đảm tài khoản chỉ nhận system role |
| `status` | `VARCHAR(24)` | No | `PENDING`, `ACTIVE`, `SUSPENDED`, `CLOSED`; CHECK constraint |
| `last_login_at` | `TIMESTAMPTZ` | Yes | Lần đăng nhập cuối, phục vụ bảo mật |
| `created_by` | `VARCHAR(100)` | Yes | Principal tạo bản ghi, khớp `BaseEntity`; NULL nếu không có actor user |
| `updated_by` | `VARCHAR(100)` | Yes | Principal cập nhật gần nhất, khớp `BaseEntity` |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |
| `active` | `BOOLEAN` | No | Mặc định TRUE; FALSE là soft delete/ẩn khỏi UI, không thay thế `status` |

### `identity.external_identity` — tài khoản đăng nhập bên thứ ba

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `provider` | `VARCHAR(32)` | No | Ví dụ `GOOGLE`, `APPLE`; CHECK theo provider hỗ trợ |
| `provider_subject` | `VARCHAR(255)` | No | Subject/user ID do provider cấp; unique cùng `provider` |
| `provider_email` | `VARCHAR(320)` | Yes | Email provider trả về, chỉ để đối chiếu |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm liên kết |
| `last_used_at` | `TIMESTAMPTZ` | Yes | Lần dùng provider gần nhất |

Role type được seed sẵn và không tạo tùy ý từ admin UI. Ghi thay đổi role assignment vào `platform.audit_entry` cùng transaction để lưu ai đổi, đổi cho ai và lúc nào. Nếu một user cần nhiều role trong cùng scope, lúc đó mới thay FK đơn bằng bảng assignment nhiều-nhiều.

## 5. Hồ sơ và tệp (`user_data`)

### `user_data.user_profile` — hồ sơ hiển thị và tùy chọn cá nhân

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `user_id` | `BIGINT` | No | PK/FK → `identity.users.id`; 1-1 với tài khoản |
| `display_name` | `VARCHAR(80)` | No | Tên hiển thị công khai |
| `first_name` | `VARCHAR(80)` | Yes | Tên cá nhân, tùy chọn |
| `last_name` | `VARCHAR(80)` | Yes | Họ, tùy chọn |
| `bio` | `VARCHAR(500)` | Yes | Giới thiệu ngắn |
| `avatar_object_id` | `BIGINT` | Yes | FK → `user_data.stored_object.id` |
| `locale` | `VARCHAR(5)` | No | `vi` hoặc `en`; locale giao diện mặc định |
| `time_zone` | `VARCHAR(64)` | No | IANA timezone, ví dụ `Asia/Ho_Chi_Minh` |
| `home_location` | `geography(POINT,4326)` | Yes | Vị trí xấp xỉ để tìm quanh đây; không lưu vị trí GPS liên tục |
| `discovery_radius_km` | `SMALLINT` | No | Bán kính tìm kiếm mặc định; CHECK khoảng hợp lý |
| `profile_visibility` | `VARCHAR(16)` | No | `PUBLIC`, `MEMBERS`, `PRIVATE` |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo hồ sơ |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |

### `user_data.user_sport_profile` — kinh nghiệm theo môn

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `sport_id` | `BIGINT` | No | FK → `catalog.sport.id`; unique với `user_id` |
| `skill_level` | `VARCHAR(16)` | Yes | `BEGINNER`, `INTERMEDIATE`, `ADVANCED`, `COMPETITIVE`; do user tự khai báo |
| `years_experience` | `NUMERIC(4,1)` | Yes | Số năm kinh nghiệm tự khai báo, >= 0 |
| `is_primary` | `BOOLEAN` | No | Môn ưu tiên hiển thị; unique partial index đảm bảo tối đa một môn chính/user |
| `visibility` | `VARCHAR(16)` | No | `PUBLIC`, `MEMBERS`, `PRIVATE` |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |

### `user_data.stored_object` — metadata file trên Cloudflare R2

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `owner_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `bucket_name` | `VARCHAR(100)` | No | Bucket R2 chứa file |
| `object_key` | `VARCHAR(512)` | No | Key bất biến của object; unique cùng bucket |
| `purpose` | `VARCHAR(32)` | No | `AVATAR`, `TEAM_LOGO`, `VENUE_PHOTO`, `EVIDENCE`, v.v. |
| `content_type` | `VARCHAR(120)` | No | MIME type đã kiểm tra khi upload |
| `size_bytes` | `BIGINT` | No | Kích thước file, >= 0 |
| `checksum_sha256` | `CHAR(64)` | Yes | Hash để kiểm tra nội dung |
| `visibility` | `VARCHAR(16)` | No | `PUBLIC` hoặc `PRIVATE`; quyết định cách backend cấp URL |
| `status` | `VARCHAR(16)` | No | `PENDING`, `READY`, `REJECTED`, `DELETED` |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm metadata được tạo |
| `deleted_at` | `TIMESTAMPTZ` | Yes | Xóa mềm metadata; worker xóa object R2 theo policy |

## 6. Danh mục và địa điểm (`catalog`)

### `catalog.sport` — môn thể thao

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `code` | `VARCHAR(40)` | No | Mã unique, ổn định như `FOOTBALL`, `BADMINTON` |
| `name_key` | `VARCHAR(120)` | No | Key dịch tên môn trong resource bundle vi/en |
| `description_key` | `VARCHAR(160)` | Yes | Key dịch mô tả môn |
| `participant_mode` | `VARCHAR(16)` | No | `TEAM`, `INDIVIDUAL` hoặc `BOTH` |
| `is_active` | `BOOLEAN` | No | Có hiện khi tạo team/activity không |
| `sort_order` | `SMALLINT` | No | Thứ tự hiển thị |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo |

### `catalog.sport_format` — format của môn

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `sport_id` | `BIGINT` | No | FK → `catalog.sport.id` |
| `code` | `VARCHAR(40)` | No | Mã format unique trong một môn, ví dụ `5V5`, `DOUBLES` |
| `name_key` | `VARCHAR(120)` | No | Key dịch tên format |
| `min_players_per_side` | `SMALLINT` | No | Số người tối thiểu mỗi bên |
| `max_players_per_side` | `SMALLINT` | No | Số người tối đa mỗi bên |
| `is_active` | `BOOLEAN` | No | Format còn được chọn không |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo |

### `catalog.venue` — sân/địa điểm thi đấu

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `name` | `VARCHAR(160)` | No | Tên sân/địa điểm |
| `description` | `VARCHAR(1000)` | Yes | Ghi chú đường vào, tiện ích hoặc hướng dẫn |
| `address_text` | `VARCHAR(300)` | No | Địa chỉ hiển thị |
| `location` | `geography(POINT,4326)` | No | Tọa độ WGS84; tạo GiST index cho tìm quanh đây |
| `created_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `managed_by_club_id` | `BIGINT` | Yes | FK → `community.club.id`; CLB quản lý địa điểm nếu có |
| `status` | `VARCHAR(16)` | No | `ACTIVE`, `HIDDEN`, `CLOSED` |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |

## 7. Câu lạc bộ và đội (`community`)

### `community.club` — câu lạc bộ/tổ chức

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `name` | `VARCHAR(120)` | No | Tên CLB |
| `slug` | `VARCHAR(140)` | No | Định danh URL unique, lowercase |
| `description` | `VARCHAR(2000)` | Yes | Giới thiệu CLB |
| `logo_object_id` | `BIGINT` | Yes | FK → `user_data.stored_object.id` |
| `visibility` | `VARCHAR(16)` | No | `PUBLIC`, `UNLISTED`, `PRIVATE` |
| `join_policy` | `VARCHAR(16)` | No | `OPEN`, `APPROVAL`, `INVITE_ONLY` |
| `created_by_user_id` | `BIGINT` | No | FK → `identity.users.id`; người tạo ban đầu |
| `status` | `VARCHAR(16)` | No | `ACTIVE`, `SUSPENDED`, `ARCHIVED` |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |

### `community.club_membership` — membership của user trong CLB

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `club_id` | `BIGINT` | No | FK → `community.club.id` |
| `user_id` | `BIGINT` | No | FK → `identity.users.id`; unique cùng `club_id` |
| `status` | `VARCHAR(16)` | No | `PENDING`, `ACTIVE`, `REJECTED`, `LEFT`, `REMOVED` |
| `role_id` | `BIGINT` | No | FK ghép với `role_scope` → `identity.access_role(id, scope)`; mặc định trỏ tới role `MEMBER` |
| `role_scope` | `VARCHAR(16)` | No | Mặc định `CLUB`; CHECK `role_scope = 'CLUB'`; discriminator để DB chỉ chấp nhận club role |
| `joined_at` | `TIMESTAMPTZ` | Yes | Thời điểm membership được duyệt |
| `invited_by_user_id` | `BIGINT` | Yes | Người mời, FK → `identity.users.id` |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm gửi đơn/gửi lời mời |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |

### `community.division` — nhóm/phân khu con trong CLB (tùy chọn)

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `club_id` | `BIGINT` | No | FK → `community.club.id` |
| `name` | `VARCHAR(120)` | No | Tên phân khu; unique theo CLB |
| `description` | `VARCHAR(1000)` | Yes | Mô tả |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |

### `community.team` — đội chơi

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `club_id` | `BIGINT` | Yes | FK → `community.club.id`; NULL nếu đội độc lập |
| `division_id` | `BIGINT` | Yes | FK → `community.division.id`; nếu có phải thuộc cùng `club_id` |
| `sport_id` | `BIGINT` | No | FK → `catalog.sport.id` |
| `sport_format_id` | `BIGINT` | Yes | FK → `catalog.sport_format.id`; NULL nếu đội chơi nhiều format |
| `name` | `VARCHAR(120)` | No | Tên đội |
| `slug` | `VARCHAR(140)` | Yes | Slug URL; unique theo CLB hoặc theo namespace đội độc lập |
| `description` | `VARCHAR(1500)` | Yes | Giới thiệu đội |
| `logo_object_id` | `BIGINT` | Yes | FK → `user_data.stored_object.id` |
| `visibility` | `VARCHAR(16)` | No | `PUBLIC`, `UNLISTED`, `PRIVATE` |
| `join_policy` | `VARCHAR(16)` | No | `OPEN`, `APPROVAL`, `INVITE_ONLY` |
| `status` | `VARCHAR(16)` | No | `ACTIVE`, `SUSPENDED`, `ARCHIVED` |
| `created_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |

### `community.team_membership` — user thuộc đội

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `team_id` | `BIGINT` | No | FK → `community.team.id` |
| `user_id` | `BIGINT` | No | FK → `identity.users.id`; unique cùng `team_id` cho membership đang hiệu lực |
| `status` | `VARCHAR(16)` | No | `PENDING`, `ACTIVE`, `REJECTED`, `LEFT`, `REMOVED` |
| `role_id` | `BIGINT` | No | FK ghép với `role_scope` → `identity.access_role(id, scope)`; mặc định trỏ tới role `MEMBER` |
| `role_scope` | `VARCHAR(16)` | No | Mặc định `TEAM`; CHECK `role_scope = 'TEAM'`; discriminator để DB chỉ chấp nhận team role |
| `jersey_number` | `SMALLINT` | Yes | Số áo tùy chọn, CHECK 0–99 |
| `joined_at` | `TIMESTAMPTZ` | Yes | Thời điểm được vào đội |
| `invited_by_user_id` | `BIGINT` | Yes | FK → `identity.users.id` |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm yêu cầu/gửi lời mời |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |
| `ended_at` | `TIMESTAMPTZ` | Yes | Thời điểm rời/bị xóa khỏi đội |

Một user có thể có nhiều row membership đang `ACTIVE` ở các team khác nhau; không đặt unique index chỉ trên `user_id`.

### `community.block_relation` — chặn user khác

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `blocker_user_id` | `BIGINT` | No | FK → `identity.users.id`; một nửa PK |
| `blocked_user_id` | `BIGINT` | No | FK → `identity.users.id`; một nửa PK; CHECK khác blocker |
| `reason_code` | `VARCHAR(40)` | Yes | Mã lý do nội bộ, không bắt buộc công khai |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm chặn |

## 8. Kèo, lời mời và điểm danh (`activity`)

### `activity.activity` — sự kiện chơi/tập/giao hữu

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `activity_type` | `VARCHAR(24)` | No | `PRACTICE`, `FRIENDLY`, `OPEN_PLAY`, `COMPETITION` |
| `sport_id` | `BIGINT` | No | FK → `catalog.sport.id` |
| `sport_format_id` | `BIGINT` | Yes | FK → `catalog.sport_format.id` |
| `created_by_user_id` | `BIGINT` | No | FK → `identity.users.id`; người lên kèo |
| `title` | `VARCHAR(160)` | No | Tiêu đề hiển thị |
| `description` | `VARCHAR(2000)` | Yes | Luật, yêu cầu hoặc ghi chú |
| `visibility` | `VARCHAR(16)` | No | `PUBLIC`, `UNLISTED`, `PRIVATE` |
| `status` | `VARCHAR(20)` | No | `DRAFT`, `OPEN`, `FULL`, `IN_PROGRESS`, `COMPLETED`, `CANCELLED` |
| `starts_at` | `TIMESTAMPTZ` | No | Giờ bắt đầu tuyệt đối |
| `ends_at` | `TIMESTAMPTZ` | No | Giờ kết thúc; CHECK > `starts_at` |
| `venue_id` | `BIGINT` | Yes | FK → `catalog.venue.id`; NULL nếu chưa chốt sân |
| `location` | `geography(POINT,4326)` | Yes | Điểm hẹn riêng nếu chưa có venue; có thể snapshot tọa độ venue khi tạo |
| `address_text` | `VARCHAR(300)` | Yes | Địa chỉ snapshot/điểm hẹn tự nhập |
| `capacity_per_side` | `SMALLINT` | Yes | Số slot mỗi bên; nếu NULL lấy từ sport format |
| `rsvp_deadline` | `TIMESTAMPTZ` | Yes | Hạn phản hồi |
| `cancel_reason` | `VARCHAR(500)` | Yes | Lý do hủy do người tổ chức nhập |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |

### `activity.activity_side` — một bên tham gia activity

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `activity_id` | `BIGINT` | No | FK → `activity.activity.id` |
| `side_number` | `SMALLINT` | No | 1 hoặc 2; unique theo activity |
| `team_id` | `BIGINT` | Yes | FK → `community.team.id`; NULL cho bên người chơi lẻ/open play |
| `side_name` | `VARCHAR(120)` | Yes | Tên hiển thị snapshot hoặc tên bên lẻ |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm bên được thêm |

### `activity.activity_invitation` — link mời có giới hạn

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `activity_id` | `BIGINT` | No | FK → `activity.activity.id` |
| `issued_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `token_hash` | `CHAR(64)` | No | SHA-256 của token ngẫu nhiên; không lưu token gốc |
| `expires_at` | `TIMESTAMPTZ` | Yes | Hạn link |
| `max_uses` | `INTEGER` | Yes | Số lượt tối đa; NULL là không giới hạn |
| `use_count` | `INTEGER` | No | Bộ đếm lượt redeem, tăng nguyên tử |
| `revoked_at` | `TIMESTAMPTZ` | Yes | Hủy link thủ công |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo link |

### `activity.rsvp` — phản hồi tham gia của từng user

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `activity_id` | `BIGINT` | No | FK → `activity.activity.id` |
| `user_id` | `BIGINT` | No | FK → `identity.users.id`; unique cùng activity |
| `activity_side_id` | `BIGINT` | Yes | FK → `activity.activity_side.id`; bên user đăng ký, NULL cho hoạt động chưa chia bên |
| `status` | `VARCHAR(16)` | No | `GOING`, `WAITLISTED`, `DECLINED`, `CANCELLED` |
| `responded_at` | `TIMESTAMPTZ` | No | Thời điểm RSVP gần nhất |
| `source` | `VARCHAR(16)` | No | `APP`, `INVITE_LINK`, `ORGANIZER` |
| `note` | `VARCHAR(300)` | Yes | Ghi chú đi cùng RSVP |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo row |

### `activity.attendance` — kết quả điểm danh thực tế

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `activity_id` | `BIGINT` | No | FK → `activity.activity.id`; một nửa composite PK |
| `user_id` | `BIGINT` | No | FK → `identity.users.id`; một nửa composite PK |
| `activity_side_id` | `BIGINT` | Yes | Bên user thực sự chơi |
| `status` | `VARCHAR(16)` | No | `PRESENT`, `NO_SHOW`, `EXCUSED` |
| `marked_by_user_id` | `BIGINT` | No | FK → `identity.users.id`; người điểm danh |
| `marked_at` | `TIMESTAMPTZ` | No | Thời điểm ghi nhận |
| `note` | `VARCHAR(300)` | Yes | Ghi chú nếu vắng/điều chỉnh |

### `activity.schedule_commitment` — thời gian user đã nhận kèo

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `activity_id` | `BIGINT` | No | FK → `activity.activity.id` |
| `starts_at` | `TIMESTAMPTZ` | No | Bắt đầu slot đã nhận |
| `ends_at` | `TIMESTAMPTZ` | No | Kết thúc slot; CHECK > bắt đầu |
| `status` | `VARCHAR(16)` | No | `ACTIVE`, `RELEASED`, `COMPLETED` |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm ghi nhận |

Dùng để cảnh báo lịch trùng. Chỉ thêm PostgreSQL exclusion constraint trên `tstzrange` nếu sản phẩm quyết định cấm cứng hai kèo giao nhau; mặc định nên cho phép user tự quyết định để tránh false positive do hoạt động dài/di chuyển.

## 9. Tìm đối thủ và Match Now (`matchmaking`)

### `matchmaking.team_search_profile` — cấu hình tìm đối thủ của đội

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `team_id` | `BIGINT` | No | PK/FK → `community.team.id`; mỗi đội có tối đa một cấu hình |
| `is_searchable` | `BOOLEAN` | No | Cho phép đội xuất hiện trong tìm kiếm |
| `search_location` | `geography(POINT,4326)` | Yes | Điểm trung tâm tìm quanh đây; GiST index |
| `radius_km` | `SMALLINT` | No | Bán kính mong muốn; CHECK khoảng hợp lý |
| `min_opponent_level` | `SMALLINT` | Yes | Mức trình độ đối thủ thấp nhất theo thang cấu hình sport |
| `max_opponent_level` | `SMALLINT` | Yes | Mức trình độ đối thủ cao nhất |
| `accepts_challenges` | `BOOLEAN` | No | Đội có nhận challenge trực tiếp không |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |

### `matchmaking.challenge` — lời mời giao hữu/tìm đối thủ

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `challenger_team_id` | `BIGINT` | No | FK → `community.team.id` |
| `challenged_team_id` | `BIGINT` | Yes | FK → `community.team.id`; NULL nghĩa là challenge mở để đội phù hợp nhận |
| `sport_id` | `BIGINT` | No | FK → `catalog.sport.id` |
| `sport_format_id` | `BIGINT` | Yes | FK → `catalog.sport_format.id` |
| `created_by_user_id` | `BIGINT` | No | FK → `identity.users.id`; phải có quyền tạo kèo cho đội |
| `preferred_starts_at` | `TIMESTAMPTZ` | Yes | Giờ mong muốn; có thể để trống để thảo luận lịch |
| `preferred_ends_at` | `TIMESTAMPTZ` | Yes | Kết thúc mong muốn |
| `venue_id` | `BIGINT` | Yes | FK → `catalog.venue.id`; địa điểm gợi ý |
| `message` | `VARCHAR(1000)` | Yes | Lời nhắn cho đội nhận |
| `status` | `VARCHAR(20)` | No | `OPEN`, `PROPOSED`, `ACCEPTED`, `DECLINED`, `EXPIRED`, `CANCELLED` |
| `expires_at` | `TIMESTAMPTZ` | Yes | Hạn challenge mở |
| `accepted_by_team_id` | `BIGINT` | Yes | FK → `community.team.id`; team nhận challenge mở |
| `activity_id` | `BIGINT` | Yes | FK → `activity.activity.id`; kèo chính thức sau khi chốt |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |

### `matchmaking.challenge_proposal` — đề xuất lịch/địa điểm thay thế

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `challenge_id` | `BIGINT` | No | FK → `matchmaking.challenge.id` |
| `proposed_by_team_id` | `BIGINT` | No | FK → `community.team.id` |
| `proposed_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `starts_at` | `TIMESTAMPTZ` | No | Giờ đề xuất bắt đầu |
| `ends_at` | `TIMESTAMPTZ` | No | Giờ đề xuất kết thúc; CHECK > bắt đầu |
| `venue_id` | `BIGINT` | Yes | FK → `catalog.venue.id` |
| `message` | `VARCHAR(500)` | Yes | Ghi chú |
| `status` | `VARCHAR(16)` | No | `PENDING`, `ACCEPTED`, `REJECTED`, `WITHDRAWN` |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm đề xuất |
| `responded_at` | `TIMESTAMPTZ` | Yes | Thời điểm trả lời |

### `matchmaking.match_code` — mã Match Now dùng một lần/có hạn

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `team_id` | `BIGINT` | No | FK → `community.team.id`; đội phát mã |
| `created_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `code_hmac` | `CHAR(64)` | No | HMAC-SHA256 của mã bằng server secret; unique, không lưu mã gốc |
| `sport_id` | `BIGINT` | No | FK → `catalog.sport.id` |
| `sport_format_id` | `BIGINT` | Yes | FK → `catalog.sport_format.id` |
| `starts_at` | `TIMESTAMPTZ` | Yes | Giờ đội muốn chơi |
| `ends_at` | `TIMESTAMPTZ` | Yes | Giờ kết thúc mong muốn |
| `venue_id` | `BIGINT` | Yes | FK → `catalog.venue.id` |
| `expires_at` | `TIMESTAMPTZ` | No | Mã hết hạn nhanh, ví dụ sau 10–30 phút |
| `status` | `VARCHAR(16)` | No | `ACTIVE`, `MATCHED`, `EXPIRED`, `REVOKED` |
| `matched_request_id` | `BIGINT` | Yes | FK → `matchmaking.match_request.id`; request được chấp nhận |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm phát mã |

Mã nên có entropy đủ cao (khuyến nghị chuỗi ngắn dễ đọc ít nhất 8 ký tự), giới hạn số lần thử theo user/IP/team và không tiết lộ mã trong log. Nếu UX bắt buộc mã số 6 chữ số, TTL phải ngắn, có rate limit chặt và chỉ lưu HMAC như trên; HMAC cần secret riêng ngoài database.

### `matchmaking.match_request` — đội nhập mã xin ghép trận

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `match_code_id` | `BIGINT` | No | FK → `matchmaking.match_code.id` |
| `requesting_team_id` | `BIGINT` | No | FK → `community.team.id`; không được trùng đội phát mã |
| `requested_by_user_id` | `BIGINT` | No | FK → `identity.users.id`; người nhập mã |
| `status` | `VARCHAR(16)` | No | `PENDING`, `ACCEPTED`, `DECLINED`, `CANCELLED`, `EXPIRED` |
| `challenge_id` | `BIGINT` | Yes | FK → `matchmaking.challenge.id`; tạo khi hai đội ghép thành công |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm nhập mã |
| `responded_at` | `TIMESTAMPTZ` | Yes | Thời điểm đội phát mã trả lời |

## 10. Giải đấu và kết quả (`competition`)

### `competition.competition_event` — giải/sự kiện thi đấu

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `name` | `VARCHAR(160)` | No | Tên giải |
| `description` | `VARCHAR(3000)` | Yes | Thể lệ và mô tả |
| `sport_id` | `BIGINT` | No | FK → `catalog.sport.id` |
| `sport_format_id` | `BIGINT` | Yes | FK → `catalog.sport_format.id` |
| `organizer_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `organizer_club_id` | `BIGINT` | Yes | FK → `community.club.id` |
| `starts_at` | `TIMESTAMPTZ` | Yes | Ngày bắt đầu |
| `ends_at` | `TIMESTAMPTZ` | Yes | Ngày kết thúc |
| `status` | `VARCHAR(16)` | No | `DRAFT`, `REGISTRATION`, `ONGOING`, `COMPLETED`, `CANCELLED` |
| `visibility` | `VARCHAR(16)` | No | `PUBLIC`, `UNLISTED`, `PRIVATE` |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |

### `competition.fixture` — một trận trong giải hoặc giao hữu

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `competition_event_id` | `BIGINT` | Yes | FK → `competition.competition_event.id`; NULL cho giao hữu ngoài giải |
| `activity_id` | `BIGINT` | Yes | FK → `activity.activity.id`, unique khi khác NULL; lịch/kèo tương ứng |
| `sport_id` | `BIGINT` | No | FK → `catalog.sport.id` |
| `side_a_team_id` | `BIGINT` | Yes | FK → `community.team.id`; NULL nếu bên lẻ |
| `side_b_team_id` | `BIGINT` | Yes | FK → `community.team.id`; phải khác side A |
| `round_name` | `VARCHAR(80)` | Yes | Vòng đấu như `Semi-final` hoặc khóa dịch tương ứng |
| `round_number` | `SMALLINT` | Yes | Số vòng để sắp xếp |
| `status` | `VARCHAR(20)` | No | `SCHEDULED`, `IN_PROGRESS`, `PENDING_RESULT`, `COMPLETED`, `CANCELLED`, `DISPUTED` |
| `winner_side` | `SMALLINT` | Yes | `1`, `2` hoặc NULL nếu hòa/chưa chốt |
| `scheduled_at` | `TIMESTAMPTZ` | Yes | Giờ thi đấu dự kiến |
| `completed_at` | `TIMESTAMPTZ` | Yes | Giờ hoàn thành/xác nhận |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |

### `competition.fixture_player` — roster snapshot của fixture

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `fixture_id` | `BIGINT` | No | FK → `competition.fixture.id`; một phần composite PK |
| `user_id` | `BIGINT` | No | FK → `identity.users.id`; một phần composite PK |
| `side_number` | `SMALLINT` | No | 1 hoặc 2; phía user thi đấu |
| `team_id` | `BIGINT` | Yes | FK → `community.team.id`; snapshot đội tại lúc thi đấu |
| `attendance_status` | `VARCHAR(16)` | No | `EXPECTED`, `PRESENT`, `NO_SHOW`, `EXCUSED` |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm chốt roster |

### `competition.result_submission` — một bên báo kết quả

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `fixture_id` | `BIGINT` | No | FK → `competition.fixture.id` |
| `submitted_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `submitting_team_id` | `BIGINT` | Yes | FK → `community.team.id`; bên gửi |
| `score_data` | `JSONB` | No | Điểm theo set/hiệp; cấu trúc validate theo sport format, ví dụ `[{"set":1,"a":21,"b":18}]` |
| `reported_winner_side` | `SMALLINT` | Yes | 1, 2 hoặc NULL nếu hòa |
| `note` | `VARCHAR(1000)` | Yes | Ghi chú kết quả |
| `status` | `VARCHAR(16)` | No | `PENDING`, `CONFIRMED`, `REJECTED`, `SUPERSEDED` |
| `submitted_at` | `TIMESTAMPTZ` | No | Thời điểm gửi |
| `resolved_at` | `TIMESTAMPTZ` | Yes | Thời điểm được xác nhận/từ chối |

## 11. Chi phí và đối soát (`billing`)

Billing ở đây chỉ theo dõi chi phí giao hữu, không phải sổ cái thanh toán trong app. Nếu sau này thu tiền thật qua cổng thanh toán, cần thêm payment intent/webhook ledger riêng.

### `billing.expense` — khoản chi của hoạt động

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `activity_id` | `BIGINT` | No | FK → `activity.activity.id` |
| `created_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `paid_by_user_id` | `BIGINT` | No | FK → `identity.users.id`; người đã ứng tiền |
| `category` | `VARCHAR(24)` | No | `VENUE`, `EQUIPMENT`, `REFRESHMENT`, `OTHER` |
| `description` | `VARCHAR(300)` | No | Nội dung chi |
| `amount_minor` | `BIGINT` | No | Số tiền VND, >= 0 |
| `currency` | `CHAR(3)` | No | Mặc định `VND`; chỉ cho phép currency hỗ trợ |
| `split_method` | `VARCHAR(16)` | No | `EQUAL`, `CUSTOM` |
| `status` | `VARCHAR(16)` | No | `DRAFT`, `CONFIRMED`, `CANCELLED` |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |

### `billing.expense_share` — phần tiền từng người cần trả

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `expense_id` | `BIGINT` | No | FK → `billing.expense.id`; một nửa composite PK |
| `user_id` | `BIGINT` | No | FK → `identity.users.id`; một nửa composite PK |
| `share_amount_minor` | `BIGINT` | No | Phần phải chịu của user, >= 0 |
| `status` | `VARCHAR(16)` | No | `OWED`, `SETTLED`, `WAIVED` |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật phần chia cuối |

Constraint ứng dụng/DB phải bảo đảm tổng share bằng `expense.amount_minor` khi expense chuyển `CONFIRMED`.

### `billing.settlement` — ghi nhận người tham gia đã hoàn tiền

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `expense_id` | `BIGINT` | No | FK → `billing.expense.id` |
| `from_user_id` | `BIGINT` | No | FK → `identity.users.id`; người trả |
| `to_user_id` | `BIGINT` | No | FK → `identity.users.id`; người nhận tiền |
| `amount_minor` | `BIGINT` | No | Số tiền VND đã/đang được ghi nhận |
| `method` | `VARCHAR(24)` | No | `CASH`, `BANK_TRANSFER`, `OTHER`; không giữ thông tin thẻ |
| `status` | `VARCHAR(16)` | No | `PENDING`, `CONFIRMED`, `REJECTED`, `CANCELLED` |
| `external_reference` | `VARCHAR(120)` | Yes | Mã giao dịch bên ngoài tùy chọn |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm người trả khai báo |
| `confirmed_at` | `TIMESTAMPTZ` | Yes | Thời điểm người nhận xác nhận |

## 12. Xác nhận trận, review và uy tín (`trust`)

### `trust.match_confirmation` — xác nhận kết quả/hoàn tất trận

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `fixture_id` | `BIGINT` | No | FK → `competition.fixture.id`; một nửa composite PK |
| `user_id` | `BIGINT` | No | FK → `identity.users.id`; một nửa composite PK |
| `decision` | `VARCHAR(16)` | No | `CONFIRM`, `DISPUTE`, `ABSTAIN` |
| `result_submission_id` | `BIGINT` | Yes | FK → `competition.result_submission.id`; kết quả user phản hồi |
| `comment` | `VARCHAR(1000)` | Yes | Lý do phản đối/ghi chú |
| `confirmed_at` | `TIMESTAMPTZ` | No | Thời điểm phản hồi |

### `trust.team_review` — review công khai giữa hai đội

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `fixture_id` | `BIGINT` | No | FK → `competition.fixture.id` |
| `reviewer_team_id` | `BIGINT` | No | FK → `community.team.id`; đội đánh giá |
| `reviewed_team_id` | `BIGINT` | No | FK → `community.team.id`; đội được đánh giá; phải khác reviewer |
| `submitted_by_user_id` | `BIGINT` | No | FK → `identity.users.id`; người đại diện gửi review |
| `overall_rating` | `SMALLINT` | No | Điểm tổng 1–5 |
| `sportsmanship_rating` | `SMALLINT` | Yes | Thái độ thi đấu 1–5 |
| `punctuality_rating` | `SMALLINT` | Yes | Đúng giờ 1–5 |
| `communication_rating` | `SMALLINT` | Yes | Phối hợp/giao tiếp 1–5 |
| `comment` | `VARCHAR(1000)` | Yes | Nhận xét công khai, qua kiểm duyệt nội dung |
| `status` | `VARCHAR(16)` | No | `PENDING`, `PUBLISHED`, `HIDDEN`, `REMOVED` |
| `submitted_at` | `TIMESTAMPTZ` | No | Thời điểm gửi |
| `published_at` | `TIMESTAMPTZ` | Yes | Thời điểm hiển thị công khai |

Unique `(fixture_id, reviewer_team_id, reviewed_team_id)` để một đội chỉ review đội kia một lần trong một fixture. Chỉ cho phép tạo nếu fixture đã hoàn tất/xác nhận và cả hai đội có roster/attendance hợp lệ.

### `trust.member_feedback` — phản hồi riêng về thành viên sau trận

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `fixture_id` | `BIGINT` | No | FK → `competition.fixture.id`; fixture đã xác nhận |
| `reviewer_user_id` | `BIGINT` | No | FK → `identity.users.id`; phải là người tham gia |
| `reviewed_user_id` | `BIGINT` | No | FK → `identity.users.id`; phải khác reviewer và cùng fixture |
| `rating` | `SMALLINT` | Yes | Phản hồi 1–5; NULL nếu chỉ báo cáo vấn đề |
| `tags` | `JSONB` | No | Danh sách tag giới hạn như `GOOD_SPORTSMANSHIP`; validate allowlist |
| `comment` | `VARCHAR(1000)` | Yes | Phản hồi riêng |
| `status` | `VARCHAR(16)` | No | `VISIBLE_TO_RECIPIENT`, `UNDER_REVIEW`, `HIDDEN` |
| `submitted_at` | `TIMESTAMPTZ` | No | Thời điểm gửi |

Unique `(fixture_id, reviewer_user_id, reviewed_user_id)`. Mặc định không công khai bảng điểm cá nhân; dùng cho phản hồi riêng và xử lý an toàn/kiểm duyệt, tránh biến một đánh giá chủ quan thành điểm xếp hạng có thể bị lạm dụng.

### `trust.reputation_event` — sổ sự kiện điều chỉnh uy tín đội

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `team_id` | `BIGINT` | No | FK → `community.team.id`; đối tượng có uy tín |
| `fixture_id` | `BIGINT` | Yes | FK → `competition.fixture.id`; nguồn từ một trận |
| `team_review_id` | `BIGINT` | Yes | FK → `trust.team_review.id`; nguồn từ review |
| `event_type` | `VARCHAR(32)` | No | `MATCH_COMPLETED`, `NO_SHOW`, `REVIEW_ADJUSTMENT`, `MODERATION_PENALTY`, `REVERSAL`, v.v. |
| `points_delta` | `NUMERIC(8,2)` | No | Điểm cộng/trừ; có thể dương hoặc âm |
| `reason` | `VARCHAR(500)` | No | Lý do giải thích được cho user/admin |
| `reverses_event_id` | `BIGINT` | Yes | FK tự tham chiếu tới event được đảo; event gốc không bị sửa/xóa |
| `created_by_user_id` | `BIGINT` | Yes | FK → `identity.users.id`; NULL nếu tạo tự động |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm ghi ledger |

Unique partial index để một source chỉ phát sinh một event cùng loại. Điểm hiện tại được tính từ ledger hoặc cache ở projection có thể rebuild; phục hồi uy tín bằng event cộng điểm hoặc reversal, không sửa lịch sử đã ghi.

### `trust.team_reputation_snapshot` — projection điểm uy tín hiện tại

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `team_id` | `BIGINT` | No | PK/FK → `community.team.id` |
| `reputation_score` | `NUMERIC(8,2)` | No | Điểm hiện tại đã áp dụng quy tắc có giới hạn; không phải ledger gốc |
| `completed_match_count` | `INTEGER` | No | Số trận đã xác minh |
| `published_review_count` | `INTEGER` | No | Số review công khai hợp lệ |
| `average_review_rating` | `NUMERIC(3,2)` | Yes | Trung bình review 1–5; NULL khi chưa có review |
| `calculated_at` | `TIMESTAMPTZ` | No | Lần tính projection cuối |
| `version` | `BIGINT` | No | Version tăng dần để xử lý cập nhật đồng thời |

Snapshot có thể tái tạo từ review và event ledger. API nên hiển thị cả số trận/review và thời điểm cập nhật để điểm không tạo cảm giác chính xác tuyệt đối khi dữ liệu còn ít.

### `trust.dispute` — tranh chấp trận/review

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `fixture_id` | `BIGINT` | Yes | FK → `competition.fixture.id`; có thể NULL cho tranh chấp review/tài khoản |
| `team_review_id` | `BIGINT` | Yes | FK → `trust.team_review.id` |
| `opened_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `category` | `VARCHAR(32)` | No | `WRONG_RESULT`, `NO_SHOW`, `ABUSIVE_BEHAVIOR`, `FAKE_REVIEW`, `OTHER` |
| `description` | `VARCHAR(2000)` | No | Nội dung khiếu nại |
| `status` | `VARCHAR(16)` | No | `OPEN`, `UNDER_REVIEW`, `RESOLVED`, `REJECTED`, `CLOSED` |
| `assigned_admin_user_id` | `BIGINT` | Yes | FK → `identity.users.id` |
| `resolution_code` | `VARCHAR(40)` | Yes | Kết quả xử lý có cấu trúc |
| `resolution_note` | `VARCHAR(2000)` | Yes | Giải thích cho các bên |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm mở |
| `resolved_at` | `TIMESTAMPTZ` | Yes | Thời điểm đóng xử lý |

### `trust.dispute_evidence` — bằng chứng của tranh chấp

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `dispute_id` | `BIGINT` | No | FK → `trust.dispute.id` |
| `submitted_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `stored_object_id` | `BIGINT` | Yes | FK → `user_data.stored_object.id`; ảnh/tệp private trong R2 |
| `note` | `VARCHAR(1000)` | Yes | Giải thích bằng chứng |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm gửi |

## 13. Thông báo (`notification`)

### `notification.outbox_event` — transactional outbox

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `event_key` | `VARCHAR(160)` | No | Khóa dedupe unique để tránh phát cùng domain event hai lần |
| `event_type` | `VARCHAR(120)` | No | Tên event như `activity.rsvp.created` |
| `aggregate_type` | `VARCHAR(80)` | No | Loại aggregate nguồn |
| `aggregate_id` | `BIGINT` | No | ID aggregate nguồn; không FK đa hình |
| `payload` | `JSONB` | No | Payload đủ để dispatch, hạn chế PII |
| `status` | `VARCHAR(16)` | No | `PENDING`, `PROCESSING`, `PUBLISHED`, `FAILED` |
| `attempt_count` | `SMALLINT` | No | Số lần retry |
| `available_at` | `TIMESTAMPTZ` | No | Thời điểm worker được lấy event |
| `published_at` | `TIMESTAMPTZ` | Yes | Thời điểm dispatch thành công |
| `last_error` | `VARCHAR(1000)` | Yes | Lỗi gần nhất đã loại bỏ secret/PII |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm ghi cùng transaction nghiệp vụ |

### `notification.notification_inbox` — thông báo trong app

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `outbox_event_id` | `BIGINT` | Yes | FK → `notification.outbox_event.id`; source event nếu có |
| `category` | `VARCHAR(40)` | No | `ACTIVITY`, `TEAM`, `MATCH`, `BILLING`, `SYSTEM` |
| `title_key` | `VARCHAR(160)` | No | Translation key tiêu đề tiếng Việt/Anh |
| `body_key` | `VARCHAR(160)` | No | Translation key nội dung |
| `template_data` | `JSONB` | No | Tham số render; không chứa secret |
| `target_path` | `VARCHAR(500)` | Yes | Deep link nội bộ đã validate |
| `read_at` | `TIMESTAMPTZ` | Yes | NULL nghĩa là chưa đọc |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo inbox item |

### `notification.notification_delivery` — trạng thái gửi email/push

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `inbox_id` | `BIGINT` | No | FK → `notification.notification_inbox.id` |
| `channel` | `VARCHAR(16)` | No | `EMAIL`, `PUSH` |
| `destination_hash` | `CHAR(64)` | Yes | Hash đích dùng debug/dedupe; không lưu endpoint/email thô ở bảng log |
| `provider_message_id` | `VARCHAR(160)` | Yes | ID Resend/provider trả về |
| `status` | `VARCHAR(16)` | No | `PENDING`, `SENT`, `DELIVERED`, `BOUNCED`, `FAILED`, `SKIPPED` |
| `attempt_count` | `SMALLINT` | No | Số lần thử |
| `next_attempt_at` | `TIMESTAMPTZ` | Yes | Lịch retry |
| `last_error_code` | `VARCHAR(80)` | Yes | Mã lỗi đã chuẩn hóa |
| `sent_at` | `TIMESTAMPTZ` | Yes | Thời điểm provider nhận gửi |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm tạo delivery |

Unique `(inbox_id, channel)` nếu mỗi notification chỉ gửi một lần mỗi kênh; retry cập nhật cùng row. Webhook Resend cần xác thực chữ ký và cập nhật theo `provider_message_id`.

### `notification.push_subscription` — thiết bị nhận push

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `provider` | `VARCHAR(16)` | No | `WEB_PUSH`, `FCM`, `APNS` |
| `endpoint` | `TEXT` | No | Endpoint/token mã hóa khi lưu; unique |
| `public_key` | `VARCHAR(255)` | Yes | Web Push public key |
| `auth_secret` | `VARCHAR(255)` | Yes | Web Push auth secret mã hóa; không log |
| `device_label` | `VARCHAR(100)` | Yes | Tên thiết bị để user quản lý |
| `expires_at` | `TIMESTAMPTZ` | Yes | Hạn token nếu provider cung cấp |
| `revoked_at` | `TIMESTAMPTZ` | Yes | User logout/thu hồi thiết bị |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm đăng ký |
| `last_seen_at` | `TIMESTAMPTZ` | Yes | Lần hoạt động gần nhất |

### `notification.notification_preference` — tùy chọn theo loại/kênh

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `user_id` | `BIGINT` | No | FK → `identity.users.id`; một phần composite PK |
| `category` | `VARCHAR(40)` | No | Nhóm notification |
| `channel` | `VARCHAR(16)` | No | `IN_APP`, `EMAIL`, `PUSH` |
| `enabled` | `BOOLEAN` | No | User cho phép loại/kênh này |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |

## 14. Quản trị và vận hành (`admin`, `platform`)

### `admin.moderation_case` — case kiểm duyệt

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `reported_by_user_id` | `BIGINT` | Yes | FK → `identity.users.id`; NULL nếu phát hiện tự động |
| `target_type` | `VARCHAR(40)` | No | `USER`, `TEAM`, `CLUB`, `ACTIVITY`, `REVIEW`, `MESSAGE` |
| `target_id` | `BIGINT` | No | ID đối tượng; validate theo target type ở module admin |
| `reason_code` | `VARCHAR(40)` | No | Mã vi phạm có cấu trúc |
| `description` | `VARCHAR(2000)` | Yes | Giải trình của người báo cáo |
| `status` | `VARCHAR(16)` | No | `OPEN`, `IN_REVIEW`, `ACTIONED`, `DISMISSED`, `APPEALED` |
| `assigned_admin_user_id` | `BIGINT` | Yes | FK → `identity.users.id` |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm mở case |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |
| `closed_at` | `TIMESTAMPTZ` | Yes | Thời điểm kết thúc |

### `admin.moderation_action` — hành động xử lý kiểm duyệt

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `case_id` | `BIGINT` | No | FK → `admin.moderation_case.id` |
| `admin_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `action_type` | `VARCHAR(32)` | No | `WARN`, `HIDE_CONTENT`, `SUSPEND_USER`, `SUSPEND_TEAM`, `RESTORE`, `DISMISS` |
| `target_type` | `VARCHAR(40)` | No | Loại đối tượng bị tác động |
| `target_id` | `BIGINT` | No | ID đối tượng |
| `reason` | `VARCHAR(1000)` | No | Lý do kiểm toán được |
| `expires_at` | `TIMESTAMPTZ` | Yes | Kết thúc hạn chế tạm thời |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm hành động |

### `platform.idempotency_record` — chống xử lý request lặp

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `principal_user_id` | `BIGINT` | Yes | FK → `identity.users.id`; NULL cho endpoint không đăng nhập |
| `operation` | `VARCHAR(120)` | No | Tên operation/route ổn định |
| `idempotency_key` | `VARCHAR(200)` | No | Key client gửi; unique theo principal + operation |
| `request_hash` | `CHAR(64)` | No | Hash payload chuẩn hóa để phát hiện dùng lại key với request khác |
| `state` | `VARCHAR(16)` | No | `IN_PROGRESS`, `COMPLETED`, `FAILED` |
| `response_status` | `SMALLINT` | Yes | HTTP status cần replay |
| `response_body` | `JSONB` | Yes | Response cần replay, TTL ngắn và tránh PII |
| `expires_at` | `TIMESTAMPTZ` | No | Hạn dọn record |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm bắt đầu xử lý |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |

### `platform.snowflake_worker_lease` — lease worker ID khi cấp động

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `worker_id` | `SMALLINT` | No | PK; node/worker ID nằm trong dải bit Snowflake đã chọn |
| `owner_instance_id` | `VARCHAR(160)` | No | Định danh duy nhất của process/pod đang giữ lease |
| `lease_until` | `TIMESTAMPTZ` | No | Hết hạn lease; worker khác chỉ nhận ID sau thời điểm này và theo transaction khóa row |
| `last_heartbeat_at` | `TIMESTAMPTZ` | No | Heartbeat gần nhất |
| `version` | `BIGINT` | No | Optimistic fencing/version để process cũ không tiếp tục cấp ID |
| `updated_at` | `TIMESTAMPTZ` | No | Lần cập nhật cuối |

Nếu chỉ chạy một instance, có thể cấu hình worker ID cố định và không cần bảng lease. Khi scale nhiều instance, lease cần transaction/row lock, heartbeat và fencing token; không được để hai process cùng cấp một worker ID đồng thời.

### `platform.audit_entry` — audit trail hành động nhạy cảm

| Field | PostgreSQL type | Null? | Chức năng |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake PK |
| `actor_user_id` | `BIGINT` | Yes | FK → `identity.users.id`; NULL cho thao tác hệ thống |
| `action` | `VARCHAR(120)` | No | Hành động như `role.granted`, `account.suspended` |
| `target_type` | `VARCHAR(60)` | No | Loại đối tượng |
| `target_id` | `BIGINT` | Yes | ID đối tượng; NULL nếu không áp dụng |
| `correlation_id` | `VARCHAR(80)` | Yes | Trace/request ID để nối log ứng dụng |
| `details` | `JSONB` | No | Metadata allowlist; tuyệt đối không lưu mật khẩu/token/secret |
| `created_at` | `TIMESTAMPTZ` | No | Thời điểm audit; append-only |

## 15. Index, constraint và quy tắc triển khai

### Constraint/unique nên có

- `users.email_normalized` và `phone`: unique partial index khi khác NULL; normalize trước khi ghi.
- `access_role(scope, code)` và `permission.code` unique; `role_permission(role_id, permission_id)` là composite PK. Composite FK `(role_id, scope)` và `(permission_id, scope)` buộc role/permission cùng scope.
- `external_identity(provider, provider_subject)` unique. Composite FK `(system_role_id, system_role_scope)`, `(role_id, role_scope)` ở `club_membership`, và `(role_id, role_scope)` ở `team_membership` buộc role assignment thuộc đúng scope; cột discriminator có CHECK cố định tương ứng `SYSTEM`, `CLUB`, `TEAM`.
- `club_membership(club_id, user_id)` và `team_membership(team_id, user_id)` không cho hai membership hiệu lực trùng; giữ lịch sử bằng status/ended timestamp.
- Partial unique index bảo đảm mỗi CLB/đội có tối đa một membership `ACTIVE` mang role `OWNER`; chuyển owner trong một transaction và ghi audit.
- `team(sport_id, sport_format_id)` không bắt buộc unique vì có nhiều đội cùng môn/format.
- `activity_side(activity_id, side_number)` unique; `rsvp(activity_id, user_id)` unique; RSVP/activity side phải cùng activity.
- `fixture.activity_id` unique khi khác NULL; fixture hai team phải khác nhau; điểm số/side/winner có CHECK.
- `team_review(fixture_id, reviewer_team_id, reviewed_team_id)` unique; reviewer và reviewed khác nhau.
- `match_code.code_hmac` unique; `match_request(match_code_id, requesting_team_id)` unique.
- Tất cả amount và count dùng CHECK `>= 0`; tất cả khoảng thời gian dùng CHECK kết thúc > bắt đầu.
- Foreign key quan trọng dùng `ON DELETE RESTRICT`; với bảng join thuần có thể `CASCADE` nếu xóa parent thực sự được phép. Tài khoản/đội có lịch sử thi đấu thường nên đóng/ẩn danh thay vì cascade xóa.

### Index hiệu năng nên có từ đầu

- B-tree trên FK và cột tra cứu phổ biến: `team_membership(user_id,status)`, `activity(status,starts_at)`, `activity_side(team_id)`, `rsvp(user_id,status)`, `fixture(status,scheduled_at)`, `notification_inbox(user_id,read_at,created_at DESC)`.
- GiST trên `user_profile.home_location`, `venue.location`, `team_search_profile.search_location`; dùng PostGIS `ST_DWithin` cho truy vấn gần đây.
- Partial index cho queue: `outbox_event(available_at)` và `notification_delivery(next_attempt_at)` với trạng thái pending/failed.
- Index unique/partial theo điều kiện nghiệp vụ, tránh index dư trên mọi cột status.

### Quy tắc giao dịch

1. Khi tạo activity và side/fixture, ghi các row liên quan trong cùng transaction.
2. Khi giữ slot RSVP, khóa activity/side hoặc dùng update có điều kiện để hai request đồng thời không vượt capacity. Không tin riêng vào `COUNT(*)` không khóa.
3. Ghi `outbox_event` cùng transaction tạo activity/challenge/RSVP; worker gửi Resend/push ngoài transaction và retry idempotent.
4. Kết quả chỉ thành `COMPLETED` sau rule xác nhận (ví dụ đại diện hai bên xác nhận hoặc admin giải quyết dispute). Sau đó mới cho review và phát reputation event.
5. Không cập nhật/xóa event ledger uy tín; tạo event điều chỉnh/reversal có người tạo và lý do.
6. Mọi endpoint tạo kèo, RSVP, thanh toán/settlement hoặc redeem Match Now cần idempotency/rate limit phù hợp.
7. Snowflake không tự đảm bảo không trùng nếu worker ID bị cấp cho hai instance. Dùng worker ID cấu hình có quản lý cho môi trường nhỏ, hoặc `snowflake_worker_lease` cho cấp động.
8. Mọi thay đổi role assignment hoặc role-permission mapping được ghi `platform.audit_entry` trong cùng transaction; không tin role/permission do client tự gửi lên.
9. Khi admin sửa role-permission, phát `rbac.policy.changed` qua outbox để các instance xóa permission cache; luôn giữ role `SYSTEM_ADMIN` cùng quyền quản trị policy không thể bị tắt từ UI.

## 16. Phạm vi thiết kế và điểm cần quyết trước migration

- Thiết kế này giả định mỗi kèo tối đa hai bên. Giải đấu nhiều vòng vẫn hỗ trợ qua `competition_event` và nhiều `fixture`; mỗi fixture vẫn là hai bên.
- `user_sport_profile.skill_level` là tự khai báo; điểm kỹ năng đáng tin cậy hơn có thể bổ sung sau khi đủ dữ liệu trận.
- Uy tín công khai ưu tiên cấp đội dựa trên trận đã xác minh. Phản hồi cá nhân để riêng và không cộng/trừ điểm tự động.
- Club/team text do người dùng nhập giữ nguyên ngôn ngữ họ viết; UI dịch qua locale. Text hệ thống và danh mục dùng translation key/resource vi-en. Nếu sau này quản trị viên cần tự sửa bản dịch danh mục, thêm bảng translation theo locale.
- `platform.snowflake_worker_lease` chỉ cần nếu cấp worker ID động; các bảng còn lại thuộc luồng nghiệp vụ dự kiến.
- Trước migration cần chốt chính sách xóa/ẩn danh user, thời gian giữ evidence, format điểm từng môn và rule xác nhận kết quả. Đây là policy nghiệp vụ ảnh hưởng constraint/retention, không cản trở việc review cấu trúc hiện tại.
