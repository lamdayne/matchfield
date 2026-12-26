# Matchfield security conventions

This is the security target for the modular monolith. Security dependencies and flows must be verified in source/POMs before being described as implemented.

## Authentication

- Authentication proves which account is making a request. Authorization decides whether that account may perform the requested action on the target resource.
- The target is Spring Security with short-lived JWT access tokens. The repository does not yet declare Spring Security, so do not assume the filter/configuration exists.
- Keep access-token claims minimal: `sub` (user ID), `iss`, `aud`, `iat`, `exp`, and `jti`/session identifier when used.
- Do not put a long-lived snapshot of every team/club permission into JWT. Team membership and role-permission grants can change before token expiry.
- Use a secure password hashing algorithm through a maintained library (Argon2id preferred where supported; otherwise an approved adaptive hash). Never store plaintext or reversible passwords.
- Validate external identity issuer/subject and do not link accounts solely because provider email strings match unless email verification policy allows it.

## Authorization and scope

Scopes are `SYSTEM`, `CLUB`, and `TEAM`.

- Role types and permission codes are defined by backend code and seeded. System administrators configure grants between existing roles and permissions in `identity.role_permission`.
- `SYSTEM` role belongs to `app_user`; `CLUB` and `TEAM` roles belong to the matching membership row.
- Resolve target scope and resource ownership on the server. A request body or path ID is input, not proof that the user belongs to that scope.
- Require account status `ACTIVE`. For club/team operations, require an `ACTIVE` membership for the exact target club/team, then verify that its role has the required permission in the same scope.
- There is no implicit inheritance between scopes. A captain in Team A has no Team B or club permissions from that role.
- Deny by default. UI checks are for presentation; every protected operation must be checked in backend code.
- Use composite scope-aware foreign keys for role-permission mapping and role assignment where described in `database.md`. Keep application checks as well, for clear errors and defense in depth.
- Protect `SYSTEM_ADMIN` from UI changes that would remove its policy-management capability. Restrict and audit bootstrap/root-admin changes.

## Authorization performance and cache

- Do not load every user's permission set. Check the relevant role/membership for the requested resource.
- Start with indexed PostgreSQL authorization lookups. Cache the small role-to-permission map only when useful.
- If grants are cached across instances, audit changes and publish an invalidation event/version. Keep membership revocation effective promptly; do not use a long-lived membership cache for sensitive writes.
- Redis is optional. Use it for shared cache or distributed rate limits when deployment scale requires it; PostgreSQL remains authoritative.

## Abuse prevention and sensitive data

- Rate-limit login, verification, password recovery, Match Now code attempts, invitation redemption, and other abuse-sensitive endpoints. Use distributed limits if there are multiple app instances.
- Match Now and invitation secrets must be high entropy, expire, be rate-limited, and be stored as keyed hashes/HMACs rather than raw reusable secrets.
- Never log passwords, JWTs, refresh tokens, R2 signed URLs, push secrets, full email/phone values, or raw Match Now codes.
- Store R2 credentials and Resend API keys in environment/secret management. Never commit them or expose them in client code.
- For the current deployment scale, use the CI provider's secret store and the hosting platform's secret manager/environment injection. Consider Vault when dynamic credentials, centralized rotation/audit, or several independently deployed services justify a dedicated secrets platform.
- Encrypt sensitive push endpoint/auth material at rest or protect it through a dedicated secret-storage design.
- Restrict evidence objects to authorized participants/moderators and use short-lived signed download URLs.
- Minimize PII in outbox payloads, logs, audit metadata, and replayable idempotency responses.

## Audit and operational rules

- Record role assignment, role-permission changes, moderation actions, account suspensions, and sensitive administrative changes in append-only audit records.
- Write an audit record in the same transaction as the change when possible.
- Do not return internal stack traces, SQL, token validation details, or provider secrets to clients.
- Keep security events useful for investigation without collecting unnecessary personal data.
- Define account deletion/anonymization, evidence retention, token revocation, and incident response policies before production launch.
