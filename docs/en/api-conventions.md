# Matchfield API conventions

These conventions are the target for the public HTTP API. Confirm framework support in the current repository before implementing optional tooling such as OpenAPI.

## Transport and routes

- Use HTTPS and JSON for browser-facing API calls.
- Proposed base path: `/api/v1`. Keep the version prefix stable; introduce a new major API version only for incompatible contract changes.
- Use resource nouns and nested paths only when a resource is scoped by its parent, e.g. `/api/v1/teams/{teamId}/activities`.
- Use HTTP methods by intent: `GET` read, `POST` create/action, `PUT` full replacement, `PATCH` partial update, `DELETE` removal/revocation.
- Do not put cross-module calls over HTTP. Modules call public Java contracts in-process; HTTP is for external clients.
- Do not expose database table names or persistence entity names as an API contract.

## JSON and field types

- Use `camelCase` JSON properties and stable English machine-readable enum codes.
- Serialize Snowflake/64-bit IDs as decimal strings, e.g. `"123456789012345"`, not JSON numbers.
- Use ISO-8601 timestamps with an explicit offset; APIs return UTC (`Z`) unless a user-facing local time is specifically requested.
- Represent money as integer minor units with a currency code, e.g. `{ "amountMinor": 250000, "currency": "VND" }`.
- Do not accept internal role IDs/permission sets as authority from client input. Accept only requested business changes and authorize them server-side.
- Avoid returning null-heavy entity dumps. Define explicit response DTOs for each use case.

## Responses and errors

- Use conventional status codes: `200` read/update, `201` create, `202` accepted for asynchronous work, `204` successful no-content action, `400` invalid input, `401` unauthenticated, `403` unauthorized, `404` absent/inaccessible resource, `406` unacceptable response format, `409` state/uniqueness/concurrency conflict, `413` payload too large, `415` unsupported content type, `422` semantic validation when adopted consistently, and `429` rate limited.
- The current response uses the `ApiResponse` envelope with `success`, `code`, `message`, and `data`; errors return `success=false`, a stable code, a safe message, and the matching HTTP status. Messages are currently English; field violations and request/correlation IDs are not included yet.
- Never expose stack traces, SQL, internal class names, secrets, or token-validation internals.
- Distinguish an invalid request (`400`) from a valid request rejected by current state (`409`) and missing authorization (`403`). Avoid leaking resource existence where privacy policy requires a `404`.

## Validation, pagination and idempotency

- Validate request DTOs at the boundary and enforce domain invariants again in the use case/transaction.
- Use bounded pagination. A simple initial contract may use `page`/`size`; use cursor pagination for high-volume feeds or nearby discovery when offset cost becomes material.
- Define deterministic sorting for paginated collections and cap maximum page size.
- Require `Idempotency-Key` for duplicate-sensitive create/redeem/settlement operations. Bind a key to principal, operation, and canonical request hash; reject reuse with a different payload.
- Rate-limit sensitive endpoints such as login, invitation redemption, and Match Now code attempts.

## Authorization and localization

- JWT authenticates the principal; resolve mutable scoped permissions on the server.
- The target resource determines whether the check is `SYSTEM`, `CLUB`, or `TEAM`. Verify active membership for the exact resource before applying its permission.
- Do not treat frontend visibility as authorization.
- Use translation keys/error codes for system messages. Respect `Accept-Language` or the user's stored locale for human-readable text (`vi`/`en`); keep machine codes stable across languages.

## Internal module contracts and API documentation

- HTTP API DTOs belong to the module that owns the use case, or the app's HTTP adapter if that convention is explicitly chosen. Cross-module Java contracts live in the owning module's `api` package.
- Never expose JPA entities/repositories through HTTP or another module's public contract.
- Keep OpenAPI generated docs synchronized with actual DTOs and security requirements. OpenAPI tooling is not currently verified in the repository.
- Document auth requirements, scope IDs, pagination, idempotency, errors, and state transitions for each endpoint.
