-- Identity module schema: account credentials, provider links, role catalog and grants.
-- V1 is the first version in the application-wide Flyway version stream; other modules use V2+.
-- Seed catalog IDs use the first custom-epoch millisecond (2026-01-01) and are below
-- runtime Snowflake IDs generated at any later millisecond. Keep the project epoch fixed.

CREATE SCHEMA IF NOT EXISTS identity;

CREATE TABLE identity.access_role (
    id BIGINT NOT NULL,
    scope VARCHAR(16) NOT NULL,
    code VARCHAR(48) NOT NULL,
    name VARCHAR(120) NOT NULL,
    description VARCHAR(500),
    is_protected BOOLEAN NOT NULL DEFAULT FALSE,
    is_assignable BOOLEAN NOT NULL DEFAULT TRUE,
    created_by VARCHAR(100),
    updated_by VARCHAR(100),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT pk_access_role PRIMARY KEY (id),
    CONSTRAINT uq_access_role_id_scope UNIQUE (id, scope),
    CONSTRAINT uq_access_role_scope_code UNIQUE (scope, code),
    CONSTRAINT ck_access_role_scope CHECK (scope IN ('SYSTEM', 'CLUB', 'TEAM'))
);

CREATE TABLE identity.permission (
    id BIGINT NOT NULL,
    scope VARCHAR(16) NOT NULL,
    code VARCHAR(120) NOT NULL,
    name VARCHAR(120) NOT NULL,
    description VARCHAR(500) NOT NULL,
    is_dangerous BOOLEAN NOT NULL DEFAULT FALSE,
    is_assignable BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_permission PRIMARY KEY (id),
    CONSTRAINT uq_permission_id_scope UNIQUE (id, scope),
    CONSTRAINT uq_permission_code UNIQUE (code),
    CONSTRAINT ck_permission_scope CHECK (scope IN ('SYSTEM', 'CLUB', 'TEAM'))
);

CREATE TABLE identity.users (
    id BIGINT NOT NULL,
    email VARCHAR(320),
    email_normalized VARCHAR(320),
    email_verified_at TIMESTAMPTZ,
    phone VARCHAR(16),
    phone_verified_at TIMESTAMPTZ,
    password VARCHAR(255),
    system_role_id BIGINT NOT NULL,
    system_role_scope VARCHAR(16) NOT NULL DEFAULT 'SYSTEM',
    status VARCHAR(24) NOT NULL,
    last_login_at TIMESTAMPTZ,
    created_by VARCHAR(100),
    updated_by VARCHAR(100),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT pk_users PRIMARY KEY (id),
    CONSTRAINT ck_users_system_role_scope CHECK (system_role_scope = 'SYSTEM'),
    CONSTRAINT ck_users_status CHECK (status IN ('PENDING', 'ACTIVE', 'SUSPENDED', 'CLOSED')),
    CONSTRAINT fk_users_system_role_scope
        FOREIGN KEY (system_role_id, system_role_scope)
        REFERENCES identity.access_role (id, scope)
        ON DELETE RESTRICT
);

CREATE UNIQUE INDEX uq_users_email_normalized
    ON identity.users (email_normalized)
    WHERE email_normalized IS NOT NULL;

CREATE UNIQUE INDEX uq_users_phone
    ON identity.users (phone)
    WHERE phone IS NOT NULL;

COMMENT ON COLUMN identity.users.phone IS 'Phone number normalized to E.164.';
COMMENT ON COLUMN identity.users.password IS 'Encoded Argon2id/bcrypt hash only; never plaintext.';
COMMENT ON COLUMN identity.users.active IS 'Soft-delete/UI visibility flag; independent of account status and authorization.';

CREATE TABLE identity.external_identity (
    id BIGINT NOT NULL,
    user_id BIGINT NOT NULL,
    provider VARCHAR(32) NOT NULL,
    provider_subject VARCHAR(255) NOT NULL,
    provider_email VARCHAR(320),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    last_used_at TIMESTAMPTZ,
    CONSTRAINT pk_external_identity PRIMARY KEY (id),
    CONSTRAINT uq_external_identity_provider_subject UNIQUE (provider, provider_subject),
    CONSTRAINT ck_external_identity_provider CHECK (provider IN ('GOOGLE', 'APPLE')),
    CONSTRAINT fk_external_identity_user
        FOREIGN KEY (user_id)
        REFERENCES identity.users (id)
        ON DELETE RESTRICT
);

CREATE INDEX idx_external_identity_user_id
    ON identity.external_identity (user_id);

CREATE TABLE identity.role_permission (
    scope VARCHAR(16) NOT NULL,
    role_id BIGINT NOT NULL,
    permission_id BIGINT NOT NULL,
    granted_by_user_id BIGINT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_role_permission PRIMARY KEY (role_id, permission_id),
    CONSTRAINT ck_role_permission_scope CHECK (scope IN ('SYSTEM', 'CLUB', 'TEAM')),
    CONSTRAINT fk_role_permission_role_scope
        FOREIGN KEY (role_id, scope)
        REFERENCES identity.access_role (id, scope)
        ON DELETE RESTRICT,
    CONSTRAINT fk_role_permission_permission_scope
        FOREIGN KEY (permission_id, scope)
        REFERENCES identity.permission (id, scope)
        ON DELETE RESTRICT,
    CONSTRAINT fk_role_permission_granted_by
        FOREIGN KEY (granted_by_user_id)
        REFERENCES identity.users (id)
        ON DELETE SET NULL
);

CREATE INDEX idx_role_permission_permission_id
    ON identity.role_permission (permission_id);

-- Built-in role catalog. SYSTEM_ADMIN is protected from permission edits in the UI.
INSERT INTO identity.access_role (
    id, scope, code, name, description, is_protected, is_assignable
) VALUES
    (4190208, 'SYSTEM', 'USER', 'User', 'Standard account for normal product features.', FALSE, TRUE),
    (4190209, 'SYSTEM', 'MODERATOR', 'Moderator', 'Handles system-wide content and moderation cases.', FALSE, TRUE),
    (4190210, 'SYSTEM', 'SYSTEM_ADMIN', 'System Administrator', 'Manages the system and configures role permissions.', TRUE, TRUE),
    (4190211, 'CLUB', 'OWNER', 'Club Owner', 'Manages club settings and members, and can transfer ownership.', FALSE, TRUE),
    (4190212, 'CLUB', 'ADMIN', 'Club Administrator', 'Manages club settings and members within granted permissions.', FALSE, TRUE),
    (4190213, 'CLUB', 'MODERATOR', 'Club Moderator', 'Moderates activity within the club.', FALSE, TRUE),
    (4190214, 'CLUB', 'MEMBER', 'Club Member', 'Views and joins club content according to visibility rules.', FALSE, TRUE),
    (4190215, 'TEAM', 'OWNER', 'Team Owner', 'Manages team settings and roles, and can transfer ownership.', FALSE, TRUE),
    (4190216, 'TEAM', 'CAPTAIN', 'Captain', 'Organizes activities, manages participation, challenges opponents, and submits results.', FALSE, TRUE),
    (4190217, 'TEAM', 'ASSISTANT_CAPTAIN', 'Assistant Captain', 'Performs permitted team operations but cannot transfer ownership.', FALSE, TRUE),
    (4190218, 'TEAM', 'MEMBER', 'Team Member', 'Views team content and participates in activities.', FALSE, TRUE);

-- Built-in permissions. Action codes remain backend-owned; policy grants are data-controlled.
INSERT INTO identity.permission (
    id, scope, code, name, description, is_dangerous, is_assignable
) VALUES
    (4190224, 'SYSTEM', 'admin.moderation.manage', 'Manage System Moderation', 'Review and act on system-wide content and moderation cases.', TRUE, TRUE),
    (4190225, 'SYSTEM', 'rbac.policy.manage', 'Manage RBAC Policy', 'Manage permission grants for existing role types.', TRUE, FALSE),
    (4190226, 'CLUB', 'club.settings.update', 'Update Club Settings', 'Change settings for the current club.', FALSE, TRUE),
    (4190227, 'CLUB', 'club.member.manage', 'Manage Club Members', 'Invite, approve, or update members of the current club.', FALSE, TRUE),
    (4190228, 'CLUB', 'club.activity.moderate', 'Moderate Club Activity', 'Moderate content and activities in the current club.', TRUE, TRUE),
    (4190229, 'CLUB', 'club.team.create', 'Create Club Team', 'Create a team within the current club.', FALSE, TRUE),
    (4190230, 'TEAM', 'team.settings.update', 'Update Team Settings', 'Change settings for the current team.', FALSE, TRUE),
    (4190231, 'TEAM', 'team.member.manage', 'Manage Team Members', 'Invite, approve, or update members of the current team.', FALSE, TRUE),
    (4190232, 'TEAM', 'team.activity.create', 'Create Team Activity', 'Create a practice, friendly match, or other activity for the current team.', FALSE, TRUE),
    (4190233, 'TEAM', 'team.activity.manage', 'Manage Team Activity', 'Update or cancel activities for the current team.', FALSE, TRUE),
    (4190234, 'TEAM', 'team.challenge.create', 'Create Team Challenge', 'Send a friendly match challenge on behalf of the current team.', FALSE, TRUE),
    (4190235, 'TEAM', 'team.result.submit', 'Submit Match Result', 'Submit a result for a match involving the current team.', FALSE, TRUE),
    (4190236, 'TEAM', 'team.activity.rsvp', 'Respond to Activity RSVP', 'Respond to an invitation or update participation for an activity.', FALSE, TRUE);

-- Initial role-permission grants. A missing row means deny.
INSERT INTO identity.role_permission (scope, role_id, permission_id, granted_by_user_id)
SELECT grant_seed.scope, role_row.id, permission_row.id, NULL
FROM (VALUES
    ('SYSTEM', 'MODERATOR', 'admin.moderation.manage'),
    ('SYSTEM', 'SYSTEM_ADMIN', 'rbac.policy.manage'),
    ('CLUB', 'OWNER', 'club.settings.update'),
    ('CLUB', 'ADMIN', 'club.settings.update'),
    ('CLUB', 'OWNER', 'club.member.manage'),
    ('CLUB', 'ADMIN', 'club.member.manage'),
    ('CLUB', 'OWNER', 'club.activity.moderate'),
    ('CLUB', 'ADMIN', 'club.activity.moderate'),
    ('CLUB', 'MODERATOR', 'club.activity.moderate'),
    ('CLUB', 'OWNER', 'club.team.create'),
    ('CLUB', 'ADMIN', 'club.team.create'),
    ('TEAM', 'OWNER', 'team.settings.update'),
    ('TEAM', 'OWNER', 'team.member.manage'),
    ('TEAM', 'CAPTAIN', 'team.member.manage'),
    ('TEAM', 'OWNER', 'team.activity.create'),
    ('TEAM', 'CAPTAIN', 'team.activity.create'),
    ('TEAM', 'ASSISTANT_CAPTAIN', 'team.activity.create'),
    ('TEAM', 'OWNER', 'team.activity.manage'),
    ('TEAM', 'CAPTAIN', 'team.activity.manage'),
    ('TEAM', 'ASSISTANT_CAPTAIN', 'team.activity.manage'),
    ('TEAM', 'OWNER', 'team.challenge.create'),
    ('TEAM', 'CAPTAIN', 'team.challenge.create'),
    ('TEAM', 'OWNER', 'team.result.submit'),
    ('TEAM', 'CAPTAIN', 'team.result.submit'),
    ('TEAM', 'ASSISTANT_CAPTAIN', 'team.result.submit'),
    ('TEAM', 'OWNER', 'team.activity.rsvp'),
    ('TEAM', 'CAPTAIN', 'team.activity.rsvp'),
    ('TEAM', 'ASSISTANT_CAPTAIN', 'team.activity.rsvp'),
    ('TEAM', 'MEMBER', 'team.activity.rsvp')
) AS grant_seed(scope, role_code, permission_code)
JOIN identity.access_role AS role_row
    ON role_row.scope = grant_seed.scope
   AND role_row.code = grant_seed.role_code
JOIN identity.permission AS permission_row
    ON permission_row.scope = grant_seed.scope
   AND permission_row.code = grant_seed.permission_code;
