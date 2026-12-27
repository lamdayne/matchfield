# Matchfield — database design

> Logical schema proposal for the Java/Maven modular monolith. The app declares the Flyway starter and PostgreSQL module; identity V1 SQL is centrally managed at `matchfield-app/src/main/resources/db/migration`. Execution against a real database is not verified yet; the other modules remain logical design.

## 1. Goals and assumptions

- PostgreSQL 17 with PostGIS for nearby venue/team discovery.
- Application-generated Snowflake `BIGINT` primary keys. Serialize IDs as strings in JSON APIs to avoid JavaScript integer precision loss.
- Store instants as UTC `TIMESTAMPTZ`; store interface locale as `VARCHAR(5)` (`vi`, `en`).
- A user may belong to multiple teams. A team belongs to at most one club; independent teams have `club_id = NULL`.
- An activity has one or two `activity_side` rows: practice can have one side, while a friendly match has two.
- Reviews and reputation events are available only after a match is completed and verified.
- Store VND amounts as integer `BIGINT`; never use floating point for money.
- File bytes live in Cloudflare R2. PostgreSQL stores object keys and metadata, never file binaries or expiring signed URLs.
- Use `VARCHAR` with `CHECK` constraints for business states so migrations can add states deliberately. Use PostgreSQL enums only for truly stable sets.
- Use foreign keys for integrity. Module boundaries are enforced in code/API contracts, not by avoiding foreign keys in the shared database.

## 2. PostgreSQL schemas and owning modules

| Schema | Maven module | Responsibility |
|---|---|---|
| `identity` | `matchfield-identity` | Login accounts, external identities, role/permission catalog and scoped RBAC |
| `user_data` | `matchfield-user` | User profiles, sports profiles, R2 object metadata |
| `catalog` | `matchfield-catalog` | Sports, formats, venues |
| `community` | `matchfield-community` | Clubs, divisions, teams, memberships and club/team roles |
| `activity` | `matchfield-activity` | Activities, sides, invitations, RSVP, attendance and schedule commitments |
| `matchmaking` | `matchfield-matchmaking` | Opponent search, challenges, proposals and Match Now codes |
| `competition` | `matchfield-competition` | Competitions, fixtures and result submissions |
| `billing` | `matchfield-billing` | Activity expenses, shares and settlements |
| `trust` | `matchfield-trust` | Match confirmation, reviews, reputation and disputes |
| `notification` | `matchfield-notification` | Transactional outbox, inbox, push subscriptions and delivery |
| `admin` | `matchfield-admin` | Moderation cases and actions |
| `platform` | `matchfield-infrastructure` | Idempotency and optional Snowflake worker leases |

The account table is named `users` to avoid PostgreSQL's reserved `USER` keyword. ORM entities extending `BaseEntity` have the shared columns `created_at`, `updated_at`, `created_by`, `updated_by`, and `active`. The actor columns are `VARCHAR(100)` to match Java `BaseEntity` and may be NULL for migration/system-created records. `active` defaults to TRUE; set it to FALSE to soft-delete/hide a row from normal UI queries, and back to TRUE to restore it. `active` controls visibility only; it does not replace `status` or determine authorization. Tables that do not extend `BaseEntity` use the table-specific fields listed below. Handle personal-data erasure/anonymization through an explicit policy.

## 3. Main relationships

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

## 4. Identity and RBAC (`identity`)

Role types are defined by code and seeded. System administrators can configure grants for existing roles through `role_permission`; permission codes remain backend-defined so administrators cannot invent actions the application does not implement. There is no implicit inheritance between `SYSTEM`, `CLUB` and `TEAM`. Each user has one system role and each membership has one role in its own scope. A user can be captain of Team A, a member of Team B, and an administrator in a club.

Role and permission names/descriptions are stored directly as English catalog text; `code` is the stable value used by authorization policy.

Initial role types:

| Scope | Role code | Intended responsibility |
|---|---|---|
| System | `USER` | Use normal account features |
| System | `MODERATOR` | Handle system-wide moderation cases/content |
| System | `SYSTEM_ADMIN` | Administer the system and configure permissions; protected from removing its own policy-management capability |
| Club | `OWNER` | Change club settings, manage members and transfer club ownership |
| Club | `ADMIN` | Manage club settings/members as allowed by policy |
| Club | `MODERATOR` | Moderate activity within the club |
| Club | `MEMBER` | View and join club content according to visibility |
| Team | `OWNER` | Manage team settings/roles and transfer team ownership |
| Team | `CAPTAIN` | Create activities, invite opponents, manage RSVP/attendance and submit results |
| Team | `ASSISTANT_CAPTAIN` | Perform allowed team operations; cannot transfer ownership |
| Team | `MEMBER` | View team content, RSVP and participate |

A team captain does not receive club-management rights. A club administrator does not automatically manage every team roster/activity. If the product needs that, define an explicit permission such as `club.team.manage` and validate the club membership and target relationship.

In Java, use separate `SystemRole`, `ClubRole`, `TeamRole` and `PermissionCode` enums/constants. Store catalog values as `VARCHAR`, not PostgreSQL enum. Authorization checks account status, active membership in the exact scope, and the role-permission mapping. For example, `team.activity.create` requires membership in the exact `team_id` being used; captain status in another team is insufficient.

### `identity.access_role` — role type catalog

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `scope` | `VARCHAR(16)` | No | `SYSTEM`, `CLUB` or `TEAM`; role scope |
| `code` | `VARCHAR(48)` | No | Stable code, unique within scope, e.g. `CAPTAIN` |
| `name` | `VARCHAR(120)` | No | Directly stored role name; no translation key |
| `description` | `VARCHAR(500)` | Yes | Directly stored role description; no translation key |
| `is_protected` | `BOOLEAN` | No | `TRUE` for `SYSTEM_ADMIN`; UI cannot edit its permissions |
| `is_assignable` | `BOOLEAN` | No | Whether the role can be assigned to users/memberships |
| `created_at` | `TIMESTAMPTZ` | No | Seed/creation time |
| `updated_at` | `TIMESTAMPTZ` | No | Last metadata update |

Declare `UNIQUE (id, scope)` so related tables can use composite foreign keys to enforce scope.

### `identity.permission` — permission code catalog

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `scope` | `VARCHAR(16)` | No | `SYSTEM`, `CLUB` or `TEAM`; may map only to a role in the same scope |
| `code` | `VARCHAR(120)` | No | Globally unique backend action code, e.g. `team.activity.create` |
| `name` | `VARCHAR(120)` | No | Directly stored permission name; no translation key |
| `description` | `VARCHAR(500)` | No | Directly stored description of the permission's effect |
| `is_dangerous` | `BOOLEAN` | No | Marks a sensitive permission for warning/extra confirmation |
| `is_assignable` | `BOOLEAN` | No | If false, grant only through a controlled seed/release |
| `created_at` | `TIMESTAMPTZ` | No | Seed/creation time |

Declare `UNIQUE (id, scope)` to support scope-enforcing composite foreign keys.

### `identity.role_permission` — permission granted to a role

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `scope` | `VARCHAR(16)` | No | `SYSTEM`, `CLUB` or `TEAM`; must match both role and permission |
| `role_id` | `BIGINT` | No | Composite FK `(role_id, scope)` → `identity.access_role(id, scope)`; part of composite primary key |
| `permission_id` | `BIGINT` | No | Composite FK `(permission_id, scope)` → `identity.permission(id, scope)`; part of composite primary key |
| `granted_by_user_id` | `BIGINT` | Yes | FK → `identity.users.id`; NULL for migration-seeded grants |
| `created_at` | `TIMESTAMPTZ` | No | Time the permission was granted |

The primary key is `(role_id, permission_id)`. Shared-scope composite foreign keys prevent a role and permission from different scopes being mapped. A row means the permission is granted; no row means deny. Revoking a grant deletes the mapping and writes an audit entry in `platform.audit_entry` in the same transaction.

Example initial permission catalog/grants:

| Permission code | Scope | Initial roles |
|---|---|---|
| `admin.moderation.manage` | SYSTEM | `MODERATOR` |
| `rbac.policy.manage` | SYSTEM | `SYSTEM_ADMIN` (protected; not editable in UI) |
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

System administrators may change grants for role types through the UI. Grants apply to that role type across all clubs/teams. The permission catalog is backend-owned; administrators cannot create new action codes in the database.

### `identity.users` — login account

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `email` | `VARCHAR(320)` | Yes | Login/contact email; nullable when another provider is used |
| `email_normalized` | `VARCHAR(320)` | Yes | Lowercase/trimmed lookup value; partial unique index when not NULL |
| `email_verified_at` | `TIMESTAMPTZ` | Yes | Email verification time |
| `phone` | `VARCHAR(16)` | Yes | E.164 phone number; partial unique index if used for login |
| `phone_verified_at` | `TIMESTAMPTZ` | Yes | Phone verification time |
| `password` | `VARCHAR(255)` | Yes | Encoded Argon2id/bcrypt password hash, never plaintext; NULL for OAuth-only login |
| `system_role_id` | `BIGINT` | No | Composite FK with `system_role_scope` → `identity.access_role(id, scope)` |
| `system_role_scope` | `VARCHAR(16)` | No | Default `SYSTEM`; CHECK `system_role_scope = 'SYSTEM'`; discriminator limiting the account to a system role |
| `status` | `VARCHAR(24)` | No | `PENDING`, `ACTIVE`, `SUSPENDED`, `CLOSED`; CHECK constraint |
| `last_login_at` | `TIMESTAMPTZ` | Yes | Last login time for security review |
| `created_by` | `VARCHAR(100)` | Yes | Creating principal, matching `BaseEntity`; NULL when there is no user actor |
| `updated_by` | `VARCHAR(100)` | Yes | Most recent updating principal, matching `BaseEntity` |
| `created_at` | `TIMESTAMPTZ` | No | Creation time |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |
| `active` | `BOOLEAN` | No | Defaults TRUE; FALSE soft-deletes/hides from UI and does not replace `status` |

### `identity.external_identity` — third-party login identity

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `provider` | `VARCHAR(32)` | No | E.g. `GOOGLE`, `APPLE`; CHECK against supported providers |
| `provider_subject` | `VARCHAR(255)` | No | Provider subject/user ID; unique with `provider` |
| `provider_email` | `VARCHAR(320)` | Yes | Email returned by provider, for comparison only |
| `created_at` | `TIMESTAMPTZ` | No | Link creation time |
| `last_used_at` | `TIMESTAMPTZ` | Yes | Most recent provider login |

## 5. User profiles and files (`user_data`)

### `user_data.user_profile` — public profile and personal preferences

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `user_id` | `BIGINT` | No | PK/FK → `identity.users.id`; one-to-one with account |
| `display_name` | `VARCHAR(80)` | No | Public display name |
| `first_name` | `VARCHAR(80)` | Yes | Optional given name |
| `last_name` | `VARCHAR(80)` | Yes | Optional family name |
| `bio` | `VARCHAR(500)` | Yes | Short introduction |
| `avatar_object_id` | `BIGINT` | Yes | FK → `user_data.stored_object.id` |
| `locale` | `VARCHAR(5)` | No | `vi` or `en`; default UI locale |
| `time_zone` | `VARCHAR(64)` | No | IANA timezone, e.g. `Asia/Ho_Chi_Minh` |
| `home_location` | `geography(POINT,4326)` | Yes | Approximate discovery location; do not store continuous GPS history |
| `discovery_radius_km` | `SMALLINT` | No | Default search radius; CHECK reasonable bounds |
| `profile_visibility` | `VARCHAR(16)` | No | `PUBLIC`, `MEMBERS`, `PRIVATE` |
| `created_at` | `TIMESTAMPTZ` | No | Profile creation time |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |

### `user_data.user_sport_profile` — user experience per sport

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `sport_id` | `BIGINT` | No | FK → `catalog.sport.id`; unique with `user_id` |
| `skill_level` | `VARCHAR(16)` | Yes | Self-reported `BEGINNER`, `INTERMEDIATE`, `ADVANCED`, `COMPETITIVE` |
| `years_experience` | `NUMERIC(4,1)` | Yes | Self-reported experience in years, >= 0 |
| `is_primary` | `BOOLEAN` | No | Preferred sport; partial unique index allows at most one primary sport/user |
| `visibility` | `VARCHAR(16)` | No | `PUBLIC`, `MEMBERS`, `PRIVATE` |
| `created_at` | `TIMESTAMPTZ` | No | Creation time |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |

### `user_data.stored_object` — Cloudflare R2 object metadata

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `owner_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `bucket_name` | `VARCHAR(100)` | No | R2 bucket name |
| `object_key` | `VARCHAR(512)` | No | Immutable object key; unique with bucket |
| `purpose` | `VARCHAR(32)` | No | E.g. `AVATAR`, `TEAM_LOGO`, `VENUE_PHOTO`, `EVIDENCE` |
| `content_type` | `VARCHAR(120)` | No | MIME type validated at upload |
| `size_bytes` | `BIGINT` | No | File size, >= 0 |
| `checksum_sha256` | `CHAR(64)` | Yes | Optional content integrity hash |
| `visibility` | `VARCHAR(16)` | No | `PUBLIC` or `PRIVATE`; controls URL issuance |
| `status` | `VARCHAR(16)` | No | `PENDING`, `READY`, `REJECTED`, `DELETED` |
| `created_at` | `TIMESTAMPTZ` | No | Metadata creation time |
| `deleted_at` | `TIMESTAMPTZ` | Yes | Soft deletion time; worker removes R2 object per policy |

## 6. Catalog and venues (`catalog`)

### `catalog.sport` — sport catalog

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `code` | `VARCHAR(40)` | No | Stable unique code, e.g. `FOOTBALL`, `BADMINTON` |
| `name_key` | `VARCHAR(120)` | No | Translation key for sport name in vi/en resource bundles |
| `description_key` | `VARCHAR(160)` | Yes | Translation key for sport description |
| `participant_mode` | `VARCHAR(16)` | No | `TEAM`, `INDIVIDUAL`, or `BOTH` |
| `is_active` | `BOOLEAN` | No | Whether it can be selected for teams/activities |
| `sort_order` | `SMALLINT` | No | Display order |
| `created_at` | `TIMESTAMPTZ` | No | Creation time |

### `catalog.sport_format` — format for a sport

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `sport_id` | `BIGINT` | No | FK → `catalog.sport.id` |
| `code` | `VARCHAR(40)` | No | Unique format code within a sport, e.g. `5V5`, `DOUBLES` |
| `name_key` | `VARCHAR(120)` | No | Format-name translation key |
| `min_players_per_side` | `SMALLINT` | No | Minimum players per side |
| `max_players_per_side` | `SMALLINT` | No | Maximum players per side |
| `is_active` | `BOOLEAN` | No | Whether the format is selectable |
| `created_at` | `TIMESTAMPTZ` | No | Creation time |

### `catalog.venue` — sports venue/location

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `name` | `VARCHAR(160)` | No | Venue name |
| `description` | `VARCHAR(1000)` | Yes | Directions, facilities, or notes |
| `address_text` | `VARCHAR(300)` | No | Display address |
| `location` | `geography(POINT,4326)` | No | WGS84 coordinates; add GiST index for nearby search |
| `created_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `managed_by_club_id` | `BIGINT` | Yes | FK → `community.club.id`; managing club, if any |
| `status` | `VARCHAR(16)` | No | `ACTIVE`, `HIDDEN`, `CLOSED` |
| `created_at` | `TIMESTAMPTZ` | No | Creation time |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |

## 7. Clubs and teams (`community`)

### `community.club` — club/organization

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `name` | `VARCHAR(120)` | No | Club name |
| `slug` | `VARCHAR(140)` | No | Unique lowercase URL identifier |
| `description` | `VARCHAR(2000)` | Yes | Club introduction |
| `logo_object_id` | `BIGINT` | Yes | FK → `user_data.stored_object.id` |
| `visibility` | `VARCHAR(16)` | No | `PUBLIC`, `UNLISTED`, `PRIVATE` |
| `join_policy` | `VARCHAR(16)` | No | `OPEN`, `APPROVAL`, `INVITE_ONLY` |
| `created_by_user_id` | `BIGINT` | No | FK → `identity.users.id`; original creator |
| `status` | `VARCHAR(16)` | No | `ACTIVE`, `SUSPENDED`, `ARCHIVED` |
| `created_at` | `TIMESTAMPTZ` | No | Creation time |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |

### `community.club_membership` — user's club membership

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `club_id` | `BIGINT` | No | FK → `community.club.id` |
| `user_id` | `BIGINT` | No | FK → `identity.users.id`; unique with `club_id` |
| `status` | `VARCHAR(16)` | No | `PENDING`, `ACTIVE`, `REJECTED`, `LEFT`, `REMOVED` |
| `role_id` | `BIGINT` | No | Composite FK with `role_scope` → `identity.access_role(id, scope)`; normally points to `MEMBER` |
| `role_scope` | `VARCHAR(16)` | No | Default `CLUB`; CHECK `role_scope = 'CLUB'`; discriminator limiting this membership to a club role |
| `joined_at` | `TIMESTAMPTZ` | Yes | Time membership was approved |
| `invited_by_user_id` | `BIGINT` | Yes | FK → `identity.users.id` |
| `created_at` | `TIMESTAMPTZ` | No | Application/request invitation time |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |

### `community.division` — optional subdivision within a club

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `club_id` | `BIGINT` | No | FK → `community.club.id` |
| `name` | `VARCHAR(120)` | No | Subdivision name; unique within club |
| `description` | `VARCHAR(1000)` | Yes | Description |
| `created_at` | `TIMESTAMPTZ` | No | Creation time |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |

### `community.team` — sports team

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `club_id` | `BIGINT` | Yes | FK → `community.club.id`; NULL for an independent team |
| `division_id` | `BIGINT` | Yes | FK → `community.division.id`; when set, must belong to the same club |
| `sport_id` | `BIGINT` | No | FK → `catalog.sport.id` |
| `sport_format_id` | `BIGINT` | Yes | FK → `catalog.sport_format.id`; NULL if team plays multiple formats |
| `name` | `VARCHAR(120)` | No | Team name |
| `slug` | `VARCHAR(140)` | Yes | URL slug; unique within club or independent-team namespace |
| `description` | `VARCHAR(1500)` | Yes | Team introduction |
| `logo_object_id` | `BIGINT` | Yes | FK → `user_data.stored_object.id` |
| `visibility` | `VARCHAR(16)` | No | `PUBLIC`, `UNLISTED`, `PRIVATE` |
| `join_policy` | `VARCHAR(16)` | No | `OPEN`, `APPROVAL`, `INVITE_ONLY` |
| `status` | `VARCHAR(16)` | No | `ACTIVE`, `SUSPENDED`, `ARCHIVED` |
| `created_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `created_at` | `TIMESTAMPTZ` | No | Creation time |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |

### `community.team_membership` — user belongs to a team

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `team_id` | `BIGINT` | No | FK → `community.team.id` |
| `user_id` | `BIGINT` | No | FK → `identity.users.id`; unique with `team_id` for effective membership |
| `status` | `VARCHAR(16)` | No | `PENDING`, `ACTIVE`, `REJECTED`, `LEFT`, `REMOVED` |
| `role_id` | `BIGINT` | No | Composite FK with `role_scope` → `identity.access_role(id, scope)`; normally points to `MEMBER` |
| `role_scope` | `VARCHAR(16)` | No | Default `TEAM`; CHECK `role_scope = 'TEAM'`; discriminator limiting this membership to a team role |
| `jersey_number` | `SMALLINT` | Yes | Optional jersey number, CHECK 0–99 |
| `joined_at` | `TIMESTAMPTZ` | Yes | Time user joined the team |
| `invited_by_user_id` | `BIGINT` | Yes | FK → `identity.users.id` |
| `created_at` | `TIMESTAMPTZ` | No | Request/invitation creation time |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |
| `ended_at` | `TIMESTAMPTZ` | Yes | Time user left or was removed |

A user may have active membership rows in multiple teams. Do not create a unique index on `user_id` alone.

### `community.block_relation` — block another user

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `blocker_user_id` | `BIGINT` | No | FK → `identity.users.id`; part of composite primary key |
| `blocked_user_id` | `BIGINT` | No | FK → `identity.users.id`; part of composite primary key; CHECK differs from blocker |
| `reason_code` | `VARCHAR(40)` | Yes | Internal reason code, not necessarily public |
| `created_at` | `TIMESTAMPTZ` | No | Block time |

## 8. Activities, invitations and attendance (`activity`)

### `activity.activity` — game/practice/open-play event

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `activity_type` | `VARCHAR(24)` | No | `PRACTICE`, `FRIENDLY`, `OPEN_PLAY`, `COMPETITION` |
| `sport_id` | `BIGINT` | No | FK → `catalog.sport.id` |
| `sport_format_id` | `BIGINT` | Yes | FK → `catalog.sport_format.id` |
| `created_by_user_id` | `BIGINT` | No | FK → `identity.users.id`; organizer |
| `title` | `VARCHAR(160)` | No | Display title |
| `description` | `VARCHAR(2000)` | Yes | Rules, requirements or notes |
| `visibility` | `VARCHAR(16)` | No | `PUBLIC`, `UNLISTED`, `PRIVATE` |
| `status` | `VARCHAR(20)` | No | `DRAFT`, `OPEN`, `FULL`, `IN_PROGRESS`, `COMPLETED`, `CANCELLED` |
| `starts_at` | `TIMESTAMPTZ` | No | Absolute start time |
| `ends_at` | `TIMESTAMPTZ` | No | End time; CHECK greater than start |
| `venue_id` | `BIGINT` | Yes | FK → `catalog.venue.id`; NULL if venue is not decided |
| `location` | `geography(POINT,4326)` | Yes | Private meeting point if no venue; may snapshot venue coordinates at creation |
| `address_text` | `VARCHAR(300)` | Yes | Address snapshot or manually entered meeting point |
| `capacity_per_side` | `SMALLINT` | Yes | Slots per side; when NULL, use sport format default |
| `rsvp_deadline` | `TIMESTAMPTZ` | Yes | RSVP deadline |
| `cancel_reason` | `VARCHAR(500)` | Yes | Organizer-provided cancellation reason |
| `created_at` | `TIMESTAMPTZ` | No | Creation time |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |

### `activity.activity_side` — one side participating in an activity

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `activity_id` | `BIGINT` | No | FK → `activity.activity.id` |
| `side_number` | `SMALLINT` | No | 1 or 2; unique within activity |
| `team_id` | `BIGINT` | Yes | FK → `community.team.id`; NULL for individual/open-play side |
| `side_name` | `VARCHAR(120)` | Yes | Display name/snapshot for an individual side |
| `created_at` | `TIMESTAMPTZ` | No | Time side was added |

### `activity.activity_invitation` — limited share/invitation link

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `activity_id` | `BIGINT` | No | FK → `activity.activity.id` |
| `issued_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `token_hash` | `CHAR(64)` | No | SHA-256 of a random token; never store raw token |
| `expires_at` | `TIMESTAMPTZ` | Yes | Link expiry |
| `max_uses` | `INTEGER` | Yes | Maximum redemptions; NULL means unlimited |
| `use_count` | `INTEGER` | No | Atomic redemption counter |
| `revoked_at` | `TIMESTAMPTZ` | Yes | Manual revocation time |
| `created_at` | `TIMESTAMPTZ` | No | Link creation time |

### `activity.rsvp` — user's response to an activity

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `activity_id` | `BIGINT` | No | FK → `activity.activity.id` |
| `user_id` | `BIGINT` | No | FK → `identity.users.id`; unique with activity |
| `activity_side_id` | `BIGINT` | Yes | FK → `activity.activity_side.id`; selected side, NULL before sides are assigned |
| `status` | `VARCHAR(16)` | No | `GOING`, `WAITLISTED`, `DECLINED`, `CANCELLED` |
| `responded_at` | `TIMESTAMPTZ` | No | Most recent response time |
| `source` | `VARCHAR(16)` | No | `APP`, `INVITE_LINK`, `ORGANIZER` |
| `note` | `VARCHAR(300)` | Yes | Note included with RSVP |
| `created_at` | `TIMESTAMPTZ` | No | Row creation time |

### `activity.attendance` — actual attendance result

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `activity_id` | `BIGINT` | No | FK → `activity.activity.id`; part of composite primary key |
| `user_id` | `BIGINT` | No | FK → `identity.users.id`; part of composite primary key |
| `activity_side_id` | `BIGINT` | Yes | Side the user actually played on |
| `status` | `VARCHAR(16)` | No | `PRESENT`, `NO_SHOW`, `EXCUSED` |
| `marked_by_user_id` | `BIGINT` | No | FK → `identity.users.id`; person who marked attendance |
| `marked_at` | `TIMESTAMPTZ` | No | Marking time |
| `note` | `VARCHAR(300)` | Yes | Absence or correction note |

### `activity.schedule_commitment` — accepted user time slot

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `activity_id` | `BIGINT` | No | FK → `activity.activity.id` |
| `starts_at` | `TIMESTAMPTZ` | No | Start of accepted slot |
| `ends_at` | `TIMESTAMPTZ` | No | End of slot; CHECK greater than start |
| `status` | `VARCHAR(16)` | No | `ACTIVE`, `RELEASED`, `COMPLETED` |
| `created_at` | `TIMESTAMPTZ` | No | Record creation time |

Use this table to warn about overlapping schedules. Add a PostgreSQL exclusion constraint on `tstzrange` only if the product decides to hard-block overlapping commitments; by default, let users decide to avoid false positives caused by travel or long activities.

## 9. Opponent discovery and Match Now (`matchmaking`)

### `matchmaking.team_search_profile` — team's opponent-search settings

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `team_id` | `BIGINT` | No | PK/FK → `community.team.id`; at most one settings row per team |
| `is_searchable` | `BOOLEAN` | No | Whether the team appears in discovery |
| `search_location` | `geography(POINT,4326)` | Yes | Search center; add GiST index |
| `radius_km` | `SMALLINT` | No | Desired radius; CHECK reasonable bounds |
| `min_opponent_level` | `SMALLINT` | Yes | Lowest acceptable opponent level for this sport's configured scale |
| `max_opponent_level` | `SMALLINT` | Yes | Highest acceptable opponent level |
| `accepts_challenges` | `BOOLEAN` | No | Whether the team accepts direct challenges |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |

### `matchmaking.challenge` — friendly-match invitation/opponent request

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `challenger_team_id` | `BIGINT` | No | FK → `community.team.id` |
| `challenged_team_id` | `BIGINT` | Yes | FK → `community.team.id`; NULL means an open challenge for a suitable team |
| `sport_id` | `BIGINT` | No | FK → `catalog.sport.id` |
| `sport_format_id` | `BIGINT` | Yes | FK → `catalog.sport_format.id` |
| `created_by_user_id` | `BIGINT` | No | FK → `identity.users.id`; creator must be authorized for the team |
| `preferred_starts_at` | `TIMESTAMPTZ` | Yes | Preferred time; may be NULL while teams discuss scheduling |
| `preferred_ends_at` | `TIMESTAMPTZ` | Yes | Preferred end time |
| `venue_id` | `BIGINT` | Yes | FK → `catalog.venue.id`; suggested venue |
| `message` | `VARCHAR(1000)` | Yes | Message to the receiving team |
| `status` | `VARCHAR(20)` | No | `OPEN`, `PROPOSED`, `ACCEPTED`, `DECLINED`, `EXPIRED`, `CANCELLED` |
| `expires_at` | `TIMESTAMPTZ` | Yes | Expiry for an open challenge |
| `accepted_by_team_id` | `BIGINT` | Yes | FK → `community.team.id`; team that accepted an open challenge |
| `activity_id` | `BIGINT` | Yes | FK → `activity.activity.id`; official activity after agreement |
| `created_at` | `TIMESTAMPTZ` | No | Creation time |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |

### `matchmaking.challenge_proposal` — alternative time/location proposal

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `challenge_id` | `BIGINT` | No | FK → `matchmaking.challenge.id` |
| `proposed_by_team_id` | `BIGINT` | No | FK → `community.team.id` |
| `proposed_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `starts_at` | `TIMESTAMPTZ` | No | Proposed start time |
| `ends_at` | `TIMESTAMPTZ` | No | Proposed end time; CHECK greater than start |
| `venue_id` | `BIGINT` | Yes | FK → `catalog.venue.id` |
| `message` | `VARCHAR(500)` | Yes | Note |
| `status` | `VARCHAR(16)` | No | `PENDING`, `ACCEPTED`, `REJECTED`, `WITHDRAWN` |
| `created_at` | `TIMESTAMPTZ` | No | Proposal time |
| `responded_at` | `TIMESTAMPTZ` | Yes | Response time |

### `matchmaking.match_code` — expiring Match Now code

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `team_id` | `BIGINT` | No | FK → `community.team.id`; code-issuing team |
| `created_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `code_hmac` | `CHAR(64)` | No | HMAC-SHA256 of the code using a server secret; unique; never store raw code |
| `sport_id` | `BIGINT` | No | FK → `catalog.sport.id` |
| `sport_format_id` | `BIGINT` | Yes | FK → `catalog.sport_format.id` |
| `starts_at` | `TIMESTAMPTZ` | Yes | Desired play time |
| `ends_at` | `TIMESTAMPTZ` | Yes | Desired end time |
| `venue_id` | `BIGINT` | Yes | FK → `catalog.venue.id` |
| `expires_at` | `TIMESTAMPTZ` | No | Short expiry, e.g. 10–30 minutes |
| `status` | `VARCHAR(16)` | No | `ACTIVE`, `MATCHED`, `EXPIRED`, `REVOKED` |
| `matched_request_id` | `BIGINT` | Yes | FK → `matchmaking.match_request.id`; accepted request |
| `created_at` | `TIMESTAMPTZ` | No | Code issue time |

Use a high-entropy, readable code (recommended: at least 8 characters), rate-limit attempts per user/IP/team, and keep the code out of logs. If the UX requires a six-digit numeric code, use a very short TTL and strict rate limits; HMAC must use a secret stored outside the database.

### `matchmaking.match_request` — team submits a Match Now code

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `match_code_id` | `BIGINT` | No | FK → `matchmaking.match_code.id` |
| `requesting_team_id` | `BIGINT` | No | FK → `community.team.id`; must differ from issuing team |
| `requested_by_user_id` | `BIGINT` | No | FK → `identity.users.id`; person who submitted code |
| `status` | `VARCHAR(16)` | No | `PENDING`, `ACCEPTED`, `DECLINED`, `CANCELLED`, `EXPIRED` |
| `challenge_id` | `BIGINT` | Yes | FK → `matchmaking.challenge.id`; created on successful match |
| `created_at` | `TIMESTAMPTZ` | No | Code submission time |
| `responded_at` | `TIMESTAMPTZ` | Yes | Issuing team's response time |

## 10. Competitions and results (`competition`)

### `competition.competition_event` — competition/event

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `name` | `VARCHAR(160)` | No | Competition name |
| `description` | `VARCHAR(3000)` | Yes | Rules and description |
| `sport_id` | `BIGINT` | No | FK → `catalog.sport.id` |
| `sport_format_id` | `BIGINT` | Yes | FK → `catalog.sport_format.id` |
| `organizer_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `organizer_club_id` | `BIGINT` | Yes | FK → `community.club.id` |
| `starts_at` | `TIMESTAMPTZ` | Yes | Start date/time |
| `ends_at` | `TIMESTAMPTZ` | Yes | End date/time |
| `status` | `VARCHAR(16)` | No | `DRAFT`, `REGISTRATION`, `ONGOING`, `COMPLETED`, `CANCELLED` |
| `visibility` | `VARCHAR(16)` | No | `PUBLIC`, `UNLISTED`, `PRIVATE` |
| `created_at` | `TIMESTAMPTZ` | No | Creation time |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |

### `competition.fixture` — competition or friendly match

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `competition_event_id` | `BIGINT` | Yes | FK → `competition.competition_event.id`; NULL for an external friendly |
| `activity_id` | `BIGINT` | Yes | FK → `activity.activity.id`, unique when non-NULL; associated activity |
| `sport_id` | `BIGINT` | No | FK → `catalog.sport.id` |
| `side_a_team_id` | `BIGINT` | Yes | FK → `community.team.id`; NULL for individual side |
| `side_b_team_id` | `BIGINT` | Yes | FK → `community.team.id`; must differ from side A |
| `round_name` | `VARCHAR(80)` | Yes | Round label such as `Semi-final` or its translation key |
| `round_number` | `SMALLINT` | Yes | Numeric round for ordering |
| `status` | `VARCHAR(20)` | No | `SCHEDULED`, `IN_PROGRESS`, `PENDING_RESULT`, `COMPLETED`, `CANCELLED`, `DISPUTED` |
| `winner_side` | `SMALLINT` | Yes | `1`, `2`, or NULL for tie/not decided |
| `scheduled_at` | `TIMESTAMPTZ` | Yes | Planned play time |
| `completed_at` | `TIMESTAMPTZ` | Yes | Completion/verification time |
| `created_at` | `TIMESTAMPTZ` | No | Creation time |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |

### `competition.fixture_player` — fixture roster snapshot

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `fixture_id` | `BIGINT` | No | FK → `competition.fixture.id`; part of composite primary key |
| `user_id` | `BIGINT` | No | FK → `identity.users.id`; part of composite primary key |
| `side_number` | `SMALLINT` | No | 1 or 2; side played for |
| `team_id` | `BIGINT` | Yes | FK → `community.team.id`; team snapshot at match time |
| `attendance_status` | `VARCHAR(16)` | No | `EXPECTED`, `PRESENT`, `NO_SHOW`, `EXCUSED` |
| `created_at` | `TIMESTAMPTZ` | No | Time roster was finalized |

### `competition.result_submission` — one side reports a result

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `fixture_id` | `BIGINT` | No | FK → `competition.fixture.id` |
| `submitted_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `submitting_team_id` | `BIGINT` | Yes | FK → `community.team.id`; reporting side |
| `score_data` | `JSONB` | No | Per-set/period scores; validate by sport format, e.g. `[{"set":1,"a":21,"b":18}]` |
| `reported_winner_side` | `SMALLINT` | Yes | 1, 2, or NULL for a tie |
| `note` | `VARCHAR(1000)` | Yes | Result note |
| `status` | `VARCHAR(16)` | No | `PENDING`, `CONFIRMED`, `REJECTED`, `SUPERSEDED` |
| `submitted_at` | `TIMESTAMPTZ` | No | Submission time |
| `resolved_at` | `TIMESTAMPTZ` | Yes | Confirmation/rejection time |

## 11. Expenses and settlement (`billing`)

Billing tracks friendly-match expenses; it is not an in-app payment ledger. If the product later accepts payments through a provider, add a separate payment-intent/webhook ledger.

### `billing.expense` — activity expense

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `activity_id` | `BIGINT` | No | FK → `activity.activity.id` |
| `created_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `paid_by_user_id` | `BIGINT` | No | FK → `identity.users.id`; person who advanced the money |
| `category` | `VARCHAR(24)` | No | `VENUE`, `EQUIPMENT`, `REFRESHMENT`, `OTHER` |
| `description` | `VARCHAR(300)` | No | Expense description |
| `amount_minor` | `BIGINT` | No | VND amount, >= 0 |
| `currency` | `CHAR(3)` | No | Defaults to `VND`; allow only supported currencies |
| `split_method` | `VARCHAR(16)` | No | `EQUAL`, `CUSTOM` |
| `status` | `VARCHAR(16)` | No | `DRAFT`, `CONFIRMED`, `CANCELLED` |
| `created_at` | `TIMESTAMPTZ` | No | Creation time |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |

### `billing.expense_share` — amount owed by each person

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `expense_id` | `BIGINT` | No | FK → `billing.expense.id`; part of composite primary key |
| `user_id` | `BIGINT` | No | FK → `identity.users.id`; part of composite primary key |
| `share_amount_minor` | `BIGINT` | No | User's share, >= 0 |
| `status` | `VARCHAR(16)` | No | `OWED`, `SETTLED`, `WAIVED` |
| `updated_at` | `TIMESTAMPTZ` | No | Last share update time |

When an expense becomes `CONFIRMED`, application/database transaction rules must ensure total shares equal `expense.amount_minor`.

### `billing.settlement` — participant repayment record

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `expense_id` | `BIGINT` | No | FK → `billing.expense.id` |
| `from_user_id` | `BIGINT` | No | FK → `identity.users.id`; payer |
| `to_user_id` | `BIGINT` | No | FK → `identity.users.id`; recipient |
| `amount_minor` | `BIGINT` | No | VND amount being recorded |
| `method` | `VARCHAR(24)` | No | `CASH`, `BANK_TRANSFER`, `OTHER`; do not store card data |
| `status` | `VARCHAR(16)` | No | `PENDING`, `CONFIRMED`, `REJECTED`, `CANCELLED` |
| `external_reference` | `VARCHAR(120)` | Yes | Optional external transaction reference |
| `created_at` | `TIMESTAMPTZ` | No | Payer declaration time |
| `confirmed_at` | `TIMESTAMPTZ` | Yes | Recipient confirmation time |

## 12. Match verification, reviews and reputation (`trust`)

### `trust.match_confirmation` — confirmation of result/completion

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `fixture_id` | `BIGINT` | No | FK → `competition.fixture.id`; part of composite primary key |
| `user_id` | `BIGINT` | No | FK → `identity.users.id`; part of composite primary key |
| `decision` | `VARCHAR(16)` | No | `CONFIRM`, `DISPUTE`, `ABSTAIN` |
| `result_submission_id` | `BIGINT` | Yes | FK → `competition.result_submission.id`; result being answered |
| `comment` | `VARCHAR(1000)` | Yes | Dispute reason/note |
| `confirmed_at` | `TIMESTAMPTZ` | No | Response time |

### `trust.team_review` — public review between teams

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `fixture_id` | `BIGINT` | No | FK → `competition.fixture.id` |
| `reviewer_team_id` | `BIGINT` | No | FK → `community.team.id`; reviewing team |
| `reviewed_team_id` | `BIGINT` | No | FK → `community.team.id`; reviewed team; must differ from reviewer |
| `submitted_by_user_id` | `BIGINT` | No | FK → `identity.users.id`; representative submitting review |
| `overall_rating` | `SMALLINT` | No | Overall score 1–5 |
| `sportsmanship_rating` | `SMALLINT` | Yes | Sportsmanship score 1–5 |
| `punctuality_rating` | `SMALLINT` | Yes | Punctuality score 1–5 |
| `communication_rating` | `SMALLINT` | Yes | Communication/coordination score 1–5 |
| `comment` | `VARCHAR(1000)` | Yes | Public comment, subject to moderation |
| `status` | `VARCHAR(16)` | No | `PENDING`, `PUBLISHED`, `HIDDEN`, `REMOVED` |
| `submitted_at` | `TIMESTAMPTZ` | No | Submission time |
| `published_at` | `TIMESTAMPTZ` | Yes | Public release time |

Unique `(fixture_id, reviewer_team_id, reviewed_team_id)` so one team reviews the other at most once per fixture. Allow creation only after fixture completion/verification and when both teams have valid roster/attendance records.

### `trust.member_feedback` — private post-match feedback about a member

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `fixture_id` | `BIGINT` | No | FK → `competition.fixture.id`; fixture must be verified |
| `reviewer_user_id` | `BIGINT` | No | FK → `identity.users.id`; must be a participant |
| `reviewed_user_id` | `BIGINT` | No | FK → `identity.users.id`; must differ from reviewer and share fixture |
| `rating` | `SMALLINT` | Yes | 1–5 feedback; NULL for issue report only |
| `tags` | `JSONB` | No | Allowlisted tags such as `GOOD_SPORTSMANSHIP`; validate against an allowlist |
| `comment` | `VARCHAR(1000)` | Yes | Private feedback |
| `status` | `VARCHAR(16)` | No | `VISIBLE_TO_RECIPIENT`, `UNDER_REVIEW`, `HIDDEN` |
| `submitted_at` | `TIMESTAMPTZ` | No | Submission time |

Unique `(fixture_id, reviewer_user_id, reviewed_user_id)`. Individual ratings are not public by default and do not automatically change public reputation; use them for private feedback and safety/moderation follow-up.

### `trust.reputation_event` — team reputation adjustment ledger

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `team_id` | `BIGINT` | No | FK → `community.team.id`; reputation subject |
| `fixture_id` | `BIGINT` | Yes | FK → `competition.fixture.id`; match source |
| `team_review_id` | `BIGINT` | Yes | FK → `trust.team_review.id`; review source |
| `event_type` | `VARCHAR(32)` | No | E.g. `MATCH_COMPLETED`, `NO_SHOW`, `REVIEW_ADJUSTMENT`, `MODERATION_PENALTY`, `REVERSAL` |
| `points_delta` | `NUMERIC(8,2)` | No | Positive or negative point adjustment |
| `reason` | `VARCHAR(500)` | No | Explainable reason for user/admin |
| `reverses_event_id` | `BIGINT` | Yes | Self-FK to reversed event; never edit/delete original event |
| `created_by_user_id` | `BIGINT` | Yes | FK → `identity.users.id`; NULL for automatic events |
| `created_at` | `TIMESTAMPTZ` | No | Ledger event time |

Use a partial unique index so one source emits at most one event of a given type. Compute current reputation from the ledger or a rebuildable projection. Recovery uses a new positive or reversal event; never rewrite history.

### `trust.team_reputation_snapshot` — current reputation projection

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `team_id` | `BIGINT` | No | PK/FK → `community.team.id` |
| `reputation_score` | `NUMERIC(8,2)` | No | Current score after bounded rules; not the source ledger |
| `completed_match_count` | `INTEGER` | No | Number of verified matches |
| `published_review_count` | `INTEGER` | No | Number of valid public reviews |
| `average_review_rating` | `NUMERIC(3,2)` | Yes | Average rating 1–5; NULL before first review |
| `calculated_at` | `TIMESTAMPTZ` | No | Last projection calculation |
| `version` | `BIGINT` | No | Incrementing version for concurrent updates |

The snapshot can be rebuilt from reviews and the event ledger. Show match/review counts and calculation time so a score with little data does not appear overly precise.

### `trust.dispute` — match/review dispute

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `fixture_id` | `BIGINT` | Yes | FK → `competition.fixture.id`; may be NULL for review/account disputes |
| `team_review_id` | `BIGINT` | Yes | FK → `trust.team_review.id` |
| `opened_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `category` | `VARCHAR(32)` | No | `WRONG_RESULT`, `NO_SHOW`, `ABUSIVE_BEHAVIOR`, `FAKE_REVIEW`, `OTHER` |
| `description` | `VARCHAR(2000)` | No | Complaint details |
| `status` | `VARCHAR(16)` | No | `OPEN`, `UNDER_REVIEW`, `RESOLVED`, `REJECTED`, `CLOSED` |
| `assigned_admin_user_id` | `BIGINT` | Yes | FK → `identity.users.id` |
| `resolution_code` | `VARCHAR(40)` | Yes | Structured outcome code |
| `resolution_note` | `VARCHAR(2000)` | Yes | Explanation to involved parties |
| `created_at` | `TIMESTAMPTZ` | No | Dispute opening time |
| `resolved_at` | `TIMESTAMPTZ` | Yes | Resolution time |

### `trust.dispute_evidence` — evidence for a dispute

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `dispute_id` | `BIGINT` | No | FK → `trust.dispute.id` |
| `submitted_by_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `stored_object_id` | `BIGINT` | Yes | FK → `user_data.stored_object.id`; private R2 evidence |
| `note` | `VARCHAR(1000)` | Yes | Evidence explanation |
| `created_at` | `TIMESTAMPTZ` | No | Submission time |

## 13. Notifications (`notification`)

### `notification.outbox_event` — transactional outbox

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `event_key` | `VARCHAR(160)` | No | Unique deduplication key to avoid publishing a domain event twice |
| `event_type` | `VARCHAR(120)` | No | Event name, e.g. `activity.rsvp.created` |
| `aggregate_type` | `VARCHAR(80)` | No | Source aggregate type |
| `aggregate_id` | `BIGINT` | No | Source aggregate ID; no polymorphic FK |
| `payload` | `JSONB` | No | Dispatch payload; minimize PII |
| `status` | `VARCHAR(16)` | No | `PENDING`, `PROCESSING`, `PUBLISHED`, `FAILED` |
| `attempt_count` | `SMALLINT` | No | Retry count |
| `available_at` | `TIMESTAMPTZ` | No | Earliest worker pickup time |
| `published_at` | `TIMESTAMPTZ` | Yes | Successful dispatch time |
| `last_error` | `VARCHAR(1000)` | Yes | Latest sanitized error; remove secrets/PII |
| `created_at` | `TIMESTAMPTZ` | No | Written in the business transaction |

### `notification.notification_inbox` — in-app notification

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `outbox_event_id` | `BIGINT` | Yes | FK → `notification.outbox_event.id`; source event if applicable |
| `category` | `VARCHAR(40)` | No | `ACTIVITY`, `TEAM`, `MATCH`, `BILLING`, `SYSTEM` |
| `title_key` | `VARCHAR(160)` | No | Vietnamese/English title translation key |
| `body_key` | `VARCHAR(160)` | No | Body translation key |
| `template_data` | `JSONB` | No | Rendering arguments; no secrets |
| `target_path` | `VARCHAR(500)` | Yes | Validated internal deep link |
| `read_at` | `TIMESTAMPTZ` | Yes | NULL means unread |
| `created_at` | `TIMESTAMPTZ` | No | Inbox item creation time |

### `notification.notification_delivery` — email/push delivery status

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `inbox_id` | `BIGINT` | No | FK → `notification.notification_inbox.id` |
| `channel` | `VARCHAR(16)` | No | `EMAIL`, `PUSH` |
| `destination_hash` | `CHAR(64)` | Yes | Hashed destination for deduplication/debugging; do not log raw endpoint/email here |
| `provider_message_id` | `VARCHAR(160)` | Yes | ID returned by Resend/provider |
| `status` | `VARCHAR(16)` | No | `PENDING`, `SENT`, `DELIVERED`, `BOUNCED`, `FAILED`, `SKIPPED` |
| `attempt_count` | `SMALLINT` | No | Attempt count |
| `next_attempt_at` | `TIMESTAMPTZ` | Yes | Retry schedule |
| `last_error_code` | `VARCHAR(80)` | Yes | Normalized error code |
| `sent_at` | `TIMESTAMPTZ` | Yes | Time provider accepted the send |
| `created_at` | `TIMESTAMPTZ` | No | Delivery creation time |

Use unique `(inbox_id, channel)` if each notification is sent once per channel; retries update the same row. Verify Resend webhook signatures and update by `provider_message_id`.

### `notification.push_subscription` — push-capable device

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `provider` | `VARCHAR(16)` | No | `WEB_PUSH`, `FCM`, `APNS` |
| `endpoint` | `TEXT` | No | Encrypted endpoint/token; unique |
| `public_key` | `VARCHAR(255)` | Yes | Web Push public key |
| `auth_secret` | `VARCHAR(255)` | Yes | Encrypted Web Push auth secret; never log |
| `device_label` | `VARCHAR(100)` | Yes | User-visible device name |
| `expires_at` | `TIMESTAMPTZ` | Yes | Token expiry if provided by provider |
| `revoked_at` | `TIMESTAMPTZ` | Yes | Logout/device revocation time |
| `created_at` | `TIMESTAMPTZ` | No | Registration time |
| `last_seen_at` | `TIMESTAMPTZ` | Yes | Most recent activity |

### `notification.notification_preference` — per-category/channel preferences

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `user_id` | `BIGINT` | No | FK → `identity.users.id`; part of composite primary key |
| `category` | `VARCHAR(40)` | No | Notification category |
| `channel` | `VARCHAR(16)` | No | `IN_APP`, `EMAIL`, `PUSH` |
| `enabled` | `BOOLEAN` | No | Whether the user allows this category/channel |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |

## 14. Administration and operations (`admin`, `platform`)

### `admin.moderation_case` — moderation case

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `reported_by_user_id` | `BIGINT` | Yes | FK → `identity.users.id`; NULL for automatic detection |
| `target_type` | `VARCHAR(40)` | No | `USER`, `TEAM`, `CLUB`, `ACTIVITY`, `REVIEW`, `MESSAGE` |
| `target_id` | `BIGINT` | No | Target ID; validate against target type in admin module |
| `reason_code` | `VARCHAR(40)` | No | Structured violation code |
| `description` | `VARCHAR(2000)` | Yes | Reporter's explanation |
| `status` | `VARCHAR(16)` | No | `OPEN`, `IN_REVIEW`, `ACTIONED`, `DISMISSED`, `APPEALED` |
| `assigned_admin_user_id` | `BIGINT` | Yes | FK → `identity.users.id` |
| `created_at` | `TIMESTAMPTZ` | No | Case opening time |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |
| `closed_at` | `TIMESTAMPTZ` | Yes | Close time |

### `admin.moderation_action` — moderation action

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `case_id` | `BIGINT` | No | FK → `admin.moderation_case.id` |
| `admin_user_id` | `BIGINT` | No | FK → `identity.users.id` |
| `action_type` | `VARCHAR(32)` | No | `WARN`, `HIDE_CONTENT`, `SUSPEND_USER`, `SUSPEND_TEAM`, `RESTORE`, `DISMISS` |
| `target_type` | `VARCHAR(40)` | No | Affected object type |
| `target_id` | `BIGINT` | No | Affected object ID |
| `reason` | `VARCHAR(1000)` | No | Auditable reason |
| `expires_at` | `TIMESTAMPTZ` | Yes | End of temporary restriction |
| `created_at` | `TIMESTAMPTZ` | No | Action time |

### `platform.idempotency_record` — duplicate-request protection

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `principal_user_id` | `BIGINT` | Yes | FK → `identity.users.id`; NULL for unauthenticated endpoint |
| `operation` | `VARCHAR(120)` | No | Stable operation/route name |
| `idempotency_key` | `VARCHAR(200)` | No | Client key; unique per principal and operation |
| `request_hash` | `CHAR(64)` | No | Hash of canonical request to detect key reuse with a different request |
| `state` | `VARCHAR(16)` | No | `IN_PROGRESS`, `COMPLETED`, `FAILED` |
| `response_status` | `SMALLINT` | Yes | HTTP status to replay |
| `response_body` | `JSONB` | Yes | Replay response; short TTL and avoid PII |
| `expires_at` | `TIMESTAMPTZ` | No | Cleanup expiry |
| `created_at` | `TIMESTAMPTZ` | No | Processing start time |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |

### `platform.snowflake_worker_lease` — dynamic worker-ID lease

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `worker_id` | `SMALLINT` | No | Primary key; node/worker ID within Snowflake's chosen bit range |
| `owner_instance_id` | `VARCHAR(160)` | No | Unique process/pod currently holding lease |
| `lease_until` | `TIMESTAMPTZ` | No | Expiry; another worker may claim only after expiry under a locked transaction |
| `last_heartbeat_at` | `TIMESTAMPTZ` | No | Most recent heartbeat |
| `version` | `BIGINT` | No | Optimistic fencing/version so a stale process cannot continue generating IDs |
| `updated_at` | `TIMESTAMPTZ` | No | Last update time |

For a single instance, use a managed static worker ID and omit this table. With multiple instances, leasing requires row locking, heartbeat and fencing so two processes never use one worker ID simultaneously.

### `platform.audit_entry` — audit trail for sensitive actions

| Field | PostgreSQL type | Nullable? | Purpose |
|---|---|---:|---|
| `id` | `BIGINT` | No | Snowflake primary key |
| `actor_user_id` | `BIGINT` | Yes | FK → `identity.users.id`; NULL for system operation |
| `action` | `VARCHAR(120)` | No | Action such as `role.granted`, `account.suspended` |
| `target_type` | `VARCHAR(60)` | No | Target object type |
| `target_id` | `BIGINT` | Yes | Target ID; NULL when not applicable |
| `correlation_id` | `VARCHAR(80)` | Yes | Trace/request ID for joining application logs |
| `details` | `JSONB` | No | Allowlisted metadata; never store passwords/tokens/secrets |
| `created_at` | `TIMESTAMPTZ` | No | Append-only audit time |

## 15. Indexes, constraints and transaction rules

### Recommended constraints and unique keys

- `users.email_normalized` and `phone`: partial unique indexes when not NULL; normalize before storage.
- `access_role(scope, code)` and `permission.code` are unique. `role_permission(role_id, permission_id)` is the composite primary key. Composite FKs `(role_id, scope)` and `(permission_id, scope)` require role and permission to share a scope.
- `external_identity(provider, provider_subject)` is unique. Composite FKs `(system_role_id, system_role_scope)` on `users`, `(role_id, role_scope)` on `club_membership`, and `(role_id, role_scope)` on `team_membership` enforce the matching role scope. Each discriminator has a fixed `SYSTEM`, `CLUB`, or `TEAM` CHECK.
- `club_membership(club_id, user_id)` and `team_membership(team_id, user_id)` must not have duplicate effective memberships; preserve history through status/end time.
- Partial unique indexes ensure at most one `ACTIVE` `OWNER` membership per club/team. Transfer ownership in one transaction and write an audit entry.
- `team(sport_id, sport_format_id)` is not unique because multiple teams can play the same sport/format.
- `activity_side(activity_id, side_number)` and `rsvp(activity_id, user_id)` are unique. RSVP side must belong to the same activity.
- `fixture.activity_id` is unique when non-NULL; fixture teams must differ; score/side/winner fields need CHECK constraints.
- `team_review(fixture_id, reviewer_team_id, reviewed_team_id)` is unique; reviewer and reviewed teams must differ.
- `match_code.code_hmac` is unique; `match_request(match_code_id, requesting_team_id)` is unique.
- All monetary amounts/counts have CHECK `>= 0`; all time ranges have CHECK `end > start`.
- Prefer `ON DELETE RESTRICT` for important FKs. Pure join tables may use `CASCADE` only where deleting the parent is actually allowed. Accounts/teams with match history should usually be closed or anonymized instead of cascading deletion.

### Initial performance indexes

- B-tree indexes for common FK/lookups: `team_membership(user_id, status)`, `activity(status, starts_at)`, `activity_side(team_id)`, `rsvp(user_id, status)`, `fixture(status, scheduled_at)`, `notification_inbox(user_id, read_at, created_at DESC)`.
- GiST indexes on `user_profile.home_location`, `venue.location`, and `team_search_profile.search_location`; use PostGIS `ST_DWithin` for nearby queries.
- Partial queue indexes on `outbox_event(available_at)` and `notification_delivery(next_attempt_at)` for pending/failed rows.
- Add unique/partial indexes for business rules; avoid indexing every status column without a query need.

### Transaction rules

1. Create an activity and its sides/fixture in one transaction.
2. When reserving RSVP capacity, lock the activity/side or use a conditional update so concurrent requests cannot overfill it. Do not rely on an unlocked `COUNT(*)` alone.
3. Write `outbox_event` in the same transaction as activity/challenge/RSVP changes. Workers send Resend/push outside the transaction and retry idempotently.
4. Move a result to `COMPLETED` only after the chosen verification rule (e.g. representatives from both sides confirm or an admin resolves a dispute). Then allow reviews and reputation events.
5. Never update/delete reputation ledger events; add a correction/reversal event with actor and reason.
6. Creation, RSVP, settlement and Match Now redemption endpoints need suitable idempotency/rate limits.
7. Snowflake does not prevent collisions if two instances share a worker ID. Manage a static worker ID for a small deployment or use `snowflake_worker_lease` for dynamic assignment.
8. Record system-role, membership-role and role-permission changes in `platform.audit_entry` in the same transaction. Never accept a role/permission from the client as authoritative.
9. On role-permission changes, publish `rbac.policy.changed` through the outbox so app instances evict permission caches. Keep `SYSTEM_ADMIN`'s policy-management capability protected from the UI.

## 16. Scope and decisions still needed before migration

- Each activity has at most two sides. Multi-round competitions use one `competition_event` and multiple two-sided `fixture` rows.
- `user_sport_profile.skill_level` is self-reported. A more trustworthy skill score can be added after sufficient verified match data exists.
- Public reputation is team-focused and based on verified matches. Individual feedback is private and does not automatically change public reputation.
- Club/team text is stored in the language entered by its author. UI locale handles system text/catalog translation keys. Add locale translation tables only if administrators need to maintain catalog translations at runtime.
- `platform.snowflake_worker_lease` is only required for dynamic worker-ID assignment; the other tables cover planned product flows.
- Before migration, finalize account erasure/anonymization, evidence retention, sport-specific score formats and result-verification rules. These policies affect constraints and retention but do not block review of the logical structure.
