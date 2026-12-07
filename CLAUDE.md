# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Keep docs in sync

Whenever a change affects behavior, endpoints, request/response fields, config, DB schema or architecture,
update **this file** and **`docs/api-integration.md`** in the same change (and `docs/taxris/taxris_guide.md`
if TaxRIS integration changed). Don't leave them for later.

## Stack

- Java 21 (via Gradle toolchain), Gradle Kotlin DSL (`build.gradle.kts`), wrapper-only (no local Gradle install required)
- Spring Boot 4.1.0: Web MVC, Data JPA, Security, Actuator, Validation, RestClient, Flyway
- PostgreSQL (driver + Flyway migrations), Lombok, JJWT (`io.jsonwebtoken`) for JWT issuance/parsing
- Base package: `com.example.ptin`

## Commands

Always use the Gradle wrapper (`./gradlew`), not a system-installed `gradle`.

```bash
./gradlew build              # full build (compiles + runs tests)
./gradlew bootRun            # run the application locally
./gradlew test               # run all tests
./gradlew test --tests "com.example.ptin.PtinApplicationTests"   # run a single test class
./gradlew test --tests "*.PtinApplicationTests.contextLoads"     # run a single test method
./gradlew compileJava compileTestJava   # fast compile-only check without running tests
```

`PtinApplicationTests` is a `@SpringBootTest` context-load test — it connects to a real PostgreSQL
datasource. Start one locally first: `docker-compose up -d` (starts `ptin-postgres` on `localhost:5433`,
db/user/password all `ptin`).

### First-time DB setup

Flyway creates the schema on first boot. Then seed the staff accounts: `psql ... -f scripts/init-db.sql`
(same script for dev, UAT and prod; it embeds BCrypt hashes of the initial passwords, overridable with
`-v superadmin_password_hash=... -v admin_password_hash=...`). Staff are seeded with usernames `superadmin` /
`admin`, a BCrypt hash and no mobile number; they log in with `{username, password}`.

### Docker images

`Dockerfile` is a multi-stage build (Gradle build stage → `eclipse-temurin:21-jre` runtime) with a
`PROFILE` build arg that gets baked in as `SPRING_PROFILES_ACTIVE`. Use the scripts under `scripts/`
rather than invoking `docker build` directly:

```bash
./scripts/docker-build-debug.sh   # ptin:debug — PROFILE=default
./scripts/docker-build-uat.sh     # ptin:uat   — PROFILE=uat
./scripts/docker-build-prod.sh    # ptin:prod  — PROFILE=prod
```

The Dockerfile uses a BuildKit cache mount for `~/.gradle` (needs BuildKit, the default on current Docker), a
layered-jar extraction so code-only changes only rebuild the last image layer, and runs as non-root `app` with
`-XX:MaxRAMPercentage=75`.

### VPN profiles

`scripts/vpn-lib.sh` is the one place VPN profiles live (`koy` default, `efiling`), used by `vpn-connect.sh`,
`deploy-uat.sh` and `test-taxris-issue-individual-tin*.sh`. Switch with `VPN_PROFILE=koy ./scripts/<script>` (or
`./scripts/vpn-connect.sh koy`). The `koy` password is `VPN_PASS_KOY` in the untracked `.uat.env`.

### Bruno CLI

`bruno/` is a Bruno v4 OpenCollection (YAML, `.yml` + `opencollection.yml`) collection (migrated from legacy `.bru`; `bruno-e2e/` too): `cd bruno && bru run --env uat --env-var password=<admin pw>` logs in as staff and lists TaxRIS call logs. Envs: `uat` (202.123.177.30:8087), `local`. The collection has one request per endpoint (auth, profile, ptin, tax-declarations, admin), ordered by `seq`; chained vars: `token`, `otpCode`, `registrationToken`, `resetToken`, `applicationId`, `taxDeclarationId`. `userId` (for `profile-update-user`) must be set manually.

`bruno-e2e/` is a separate Bruno collection holding the end-to-end test of the new-user flow (register → login →
profile if incomplete → submit PTIN → admin approve → TaxRIS issuance → user reads TIN):
`cd bruno-e2e && bru run new-user-flow --env uat --env-var adminPassword=<admin pw>` (env `local` also exists).
Each run registers a fresh random mobile number (no delete endpoint, so test users accumulate) and reads the OTP
from the response message, so it needs `otp.expose-in-response=true` — **never run it against prod**. Approve calls
the real TaxRIS, so the run fails at `10-ptin-approve` if issuance fails (the test asserts `status == ISSUED`).

Extra scenario folders in the same collection (each is self-contained: it registers a fresh applicant and, where
needed, logs in as admin by reusing the `new-user-flow` requests; all need `otp.expose-in-response=true`):

| Folder | Covers |
|---|---|
| `auth-negative` | invalid/duplicate mobile (400/409), OTP wrong code, resend cooldown and attempt ceiling (429), bad flow token (401), wrong password / unknown account (401), bad login identifiers (400), missing/garbage/flow token on `/auth/me` (401), password change policy |
| `lockout-and-reset` | 5 failed logins lock (423), forgot-password reset clears the lock, old password rejected, reset token single-use, no account enumeration |
| `admin-permissions` | applicant gets 403 on admin endpoints, temporary-password flow (404 unknown, forced reset, temp password stops working, reset token spent) |
| `ptin-reject-and-negative` | profile 422/400, submit validation, one-application-per-user 409, applicant 403s, admin edit, reject, and 409s on re-reject / approve / retry / edit of a REJECTED application, no reapply |
| `tax-declaration-negative` | declare without an issued PTIN (422), invalid body (400), no token (401), unknown id (404) |
| `labor-flow` | LABOR submit, `managePTinInformation` audited in TaxRIS logs, approve outcome ISSUED or ISSUANCE_FAILED, retry branch (409 if ISSUED, else `PTIN_RETRY` attempt 2) |
| `error-handling` | framework-level errors keep their status and the `ApiResponse` envelope: malformed JSON / empty body (400), wrong content type (415), wrong method (405), unknown path (404, 401 when anonymous), invalid UUID / sort / date / enum (400) |
| `tax-declaration-retry` | **local only, needs `scripts/fake-taxris.py`**: rejected declaration is `FAILED` + retryable, retry succeeds as attempt 2 (audit log has attempts 1 and 2), duplicate invoice 409, `SUBMITTED` not retryable, timeout is `UNKNOWN` and retryable |

Run one with `cd bruno-e2e && bru run <folder> --env uat --env-var adminPassword=<admin pw>`. Not covered: a successful tax declaration and a second user reading someone else's application.

## Configuration

`application.yaml` is the base config (env-var placeholders with dev-friendly defaults, e.g.
`${PTIN_DB_URL:jdbc:postgresql://localhost:5433/ptin}`). `application-uat.yaml` / `application-prod.yaml`
overlay only non-secret, environment-specific behavior (logging levels, `otp.expose-in-response`).
**Convention: real secrets/environment endpoints go through env-var placeholders in the base file
(injected by the deployment platform at runtime); profile YAML files are for behavioral differences
only, never for secrets.**
The TaxRIS settings (`ptin.mediation.*`) live only in `application.yaml`; `application-uat.yaml` must not redefine them
(it once did, with an empty `sys` and a different `hash-key`, which made UAT calls fail with TaxRIS code 904). Per-environment
values come from `PTIN_MEDIATION_*` env vars (see `.uat.env.example`).

One auth toggle differs per environment:

- `otp.expose-in-response` (`true` by default and in `uat`, `false` in `prod`) — echo the plaintext
  OTP in the API response `message`, for environments without a real SMS gateway wired up.

The remaining OTP/password policy lives in `otp.*` and `auth.password.*` and is bound to the
`OtpProperties` / `PasswordLoginProperties` records in `auth/config` (durations are ISO/Boot duration
strings like `5m`, `60s`, `1h` — not `*-seconds` ints).

## Architecture

DDD modular monolith with a hexagonal (ports & adapters) layout repeated per bounded context. Modules
live under `com.example.ptin.<module>`: `auth`, `profile`, `ptin` (PTIN application/issuance), and
`shared` (cross-cutting). Each module follows:

```
<module>/
  domain/
    model/        aggregates, value objects (records), enums — pure Java, no Spring
    exception/     extend shared.exception.DomainException (carries an HttpStatus)
    event/         domain events for cross-module pub/sub
    port/in/       use-case interfaces + nested Command/Result records (driving ports)
    port/out/      repository/gateway interfaces (driven ports)
  application/
    usecase/       package-private @Service classes implementing port/in, depend only on port/out
  infrastructure/
    rest/          @RestController + request/response DTO records
    persistence/   @Entity + Spring Data JpaRepository + RepositoryAdapter (implements port/out) + Mapper
    otp/, acl/, mediation/, event/, config/, client/   other adapter kinds as needed
```

`shared` holds cross-cutting infra. `shared/mediation` is the single `TaxRisClient` for every TaxRIS
endpoint (`issueIndividualTin`, `managePTinInformation`, `callAddress`, plus a raw `post` used by the
tax-declaration adapter); each call is audited in `taxris_api_call_logs` (readable by admins at `GET /api/v1/admin/taxris-logs`) (function source, reference id,
triggered by, URL, headers, body with `HASH_KEY` redacted, response, result code/message, attempt no).
A PTIN application has a `PtinType`: `INDIVIDUAL` → `issueIndividualTin`, `LABOR` (requires `laboId`) →
`managePTinInformation`. Also: `shared/exception` (DomainException,
GlobalExceptionHandler), `shared/web` (`ApiResponse<T>` envelope, CORS), `shared/identity` (`UserId`),
`shared/security` (JWT filter/provider/config), `shared/persistence` (`AuditableJpaEntity`, JPA
auditing config).

**Modules never reach into another module's `application`/`infrastructure` layers** — cross-module
calls go through the target module's `domain.port.in` interfaces only. Two patterns are used:

- **Domain events**, published via `ApplicationEventPublisher` and consumed by a
  `@TransactionalEventListener(phase = TransactionPhase.AFTER_COMMIT)` in the consuming module's
  `infrastructure/event` package (e.g. `auth`'s `UserRegisteredEvent` → `profile`'s
  `UserRegisteredEventListener` auto-creates an empty `Profile`).
- **Anti-corruption-layer adapters**: a module's `infrastructure/acl` adapter implements that module's
  own `domain/port/out` interface by calling into another module's `domain.port.in` use case (e.g.
  `ptin`'s `ProfileCompletionAdapter` implements `ProfileCompletionPort` by calling `profile`'s
  `GetProfileUseCase`).

### Transaction pattern for post-commit side effects

`PtinApplicationApprovedEventListener` (AFTER_COMMIT) invokes `PtinMediationCoordinator`, which calls
the external TIN mediation service and then persists the outcome via
`PtinApplicationTransactionalGateway`. Two non-obvious things are load-bearing here, both documented
in that gateway's Javadoc — read it before changing this flow:

- The gateway is a **separate Spring bean** (not just separate methods) so its `@Transactional`
  methods go through a real proxy — self-invocation within the same class silently skips
  `@Transactional`.
- Its methods use **`Propagation.REQUIRES_NEW`**, not the default. An AFTER_COMMIT listener runs
  before Spring unbinds the just-committed transaction's EntityManager from the thread; default
  propagation would silently participate in that already-committed, about-to-be-discarded session
  instead of opening a fresh one, and writes would never flush.
- The read, the external HTTP call, and the write are deliberately **not** wrapped in one transaction
  (`PtinMediationCoordinator` itself isn't `@Transactional`) so a DB connection doesn't sit idle for
  the duration of the outbound call.

### Tax declarations

`DeclareTaxService` saves the declaration as `PENDING` (committed, so a crash cannot leave TaxRIS holding a declaration we
have no record of), calls TaxRIS via `TaxSubmissionCoordinator` (not `@Transactional`: no DB connection across the HTTP
call), then updates the row: `SUBMITTED`, `FAILED` (explicit rejection) or `UNKNOWN` (no usable reply, TaxRIS may have
recorded it). `POST /tax-declarations/{id}/retry` (owner only) claims the row in `TaxDeclarationTransactionalGateway`
(`FOR UPDATE`, back to `PENDING`, `retry_count++`) and resubmits; `attemptNo = retryCount + 1` goes to the audit log. A
`PENDING` older than 2 min (`TaxDeclaration.STALE_PENDING`) is treated as abandoned and is retryable. Migration V9 adds a
unique index on `(tin, invoice_number)` for non-`FAILED` rows (one live declaration per invoice, 409 otherwise).
`scripts/fake-taxris.py` is a local fake TaxRIS (rejection on first call for `*REJECT*` invoices, timeout for `*HANG*`)
for the `bruno-e2e/tax-declaration-retry` scenario: start it, then run the app with
`PTIN_MEDIATION_BASE_URL=http://localhost:9099`.

### Auth model

Each multi-step flow is a state machine: an OTP is exchanged for a short-lived signed **flow token**
(JWT, `security.jwt.flow-token-expiry-seconds`, 10 min, `purpose` claim = `REGISTRATION` /
`PASSWORD_RESET`, no role), and only that token unlocks the last step. `JwtTokenProvider.parse`
rejects flow tokens and `parseFlowToken` rejects access tokens, so neither can stand in for the other.

- **Register** — `/register/otp/request` (409 if the number is already active; no row is written) →
  `/register/otp/verify` (returns registration token) → `/register/complete` `{registrationToken,
  password}` creates the ACTIVE `APPLICANT` and publishes `UserRegisteredEvent`. Nothing durable exists
  until `complete`, so a user who abandons after verify simply requests a fresh OTP and starts over.
- **Login** — `/login/password` takes `{mobileNumber | tin | username, password}` (exactly one identifier; TIN
  works once a PTIN is `ISSUED`; `username` is staff-only). Unknown accounts burn a decoy BCrypt check and get the same 401 as a
  wrong password. Lockout after `auth.password.max-failed-attempts` (423).
- **Forgot password** — `/forgot-password/otp/request` always returns the generic success message
  (unknown numbers and throttled requests are swallowed) → `/forgot-password/otp/verify` (returns reset
  token) → `/forgot-password/reset` `{resetToken, newPassword}`; clears any lockout. A reset token is
  single-use: it carries a `ver` claim (the user's `passwordVersion()`, epoch millis of `passwordUpdatedAt`) and is rejected once the password has changed, with no clock-granularity race.
- **Temporary password (support fallback)** — `POST /api/v1/admin/users/temporary-password`
  `{mobileNumber}` (`@PreAuthorize("hasRole('ADMIN')")`; applicants only — staff have no mobile) generates a random 12-char password, stores its hash
  with `must_change_password = true`, and returns it once for the admin to relay. Logging in with it
  returns `passwordChangeRequired: true` plus a `resetToken` instead of a session; the user spends it on
  `/forgot-password/reset`, which clears the flag.
- **Password policy** — 8 chars minimum (72 bytes max, BCrypt limit). Missing upper/lower/digit mix is
  accepted but reported as `passwordStrength: WEAK` in the response.
- `POST /api/v1/auth/password` (authenticated) changes the password; accounts that predate password
  registration have none, so they onboard through forgot-password (OTP login no longer exists).

`auth` learns about TINs through its own `TaxpayerTinLookupPort` (`infrastructure/acl/PtinTinLookupAdapter`
→ `ptin`'s `FindIssuedTinUseCase`), never by reaching into the `ptin` module.

OTP codes are generated in-memory, hashed with BCrypt before persisting (`OtpChallenge` never stores
the plaintext code), and sent via the `OtpSender` port — `LoggingOtpSenderAdapter` is a placeholder
that just logs the code; swap it for a real SMS gateway per environment via `@Profile` if/when one
exists (no `@Profile`-based adapter swapping exists yet — this would be the first). Both OTP
flows (registration, password reset) issue through the single `OtpChallengeIssuer`, which enforces the resend cooldown and
per-window rate limit and retires any still-outstanding code for the same number+purpose.

**Failed-attempt counters must be committed in their own transaction.** `OtpChallengeTransactionalGateway`
and `UserCredentialTransactionalGateway` both use `Propagation.REQUIRES_NEW` and both *return* an
outcome enum (`OtpVerificationResult` / `PasswordAuthenticationResult`) instead of throwing —
the caller invokes `ensureSuccess()` only after the gateway has committed. This is load-bearing, not
style: a failed attempt signals failure by throwing, which rolls the caller's transaction back, so an
increment made inside that transaction is discarded and the ceiling is never reached. Both gateways
also load their row `FOR UPDATE` (`lockActiveChallenge` / `lockById`) so concurrent attempts serialise
instead of losing updates.

Security is stateless (`SessionCreationPolicy.STATELESS`, no CSRF): `JwtAuthenticationFilter` reads
the `Authorization: Bearer` header, parses the JWT, and populates an `AuthenticatedPrincipal` with a
single `ROLE_<UserRole>` authority (`APPLICANT`, `ADMIN` or `SUPERADMIN`). `SecurityConfig` only permits
`/api/v1/auth/register/**`, `/api/v1/auth/login/**`, `/api/v1/auth/forgot-password/**`, and
`/actuator/health` without auth. **Role gating for admin-only actions
(`approve`/`reject`/`retry`/list/search, edit application, edit user profile) is enforced with `@PreAuthorize("hasRole('ADMIN')")` on
the application-service methods, not in the controller** — `MethodSecurityConfig` enables this.
`SUPERADMIN` inherits `ADMIN` via the `RoleHierarchy` bean in `SecurityConfig`, so `hasRole('ADMIN')` is enough for both.
Admins edit an application's form with `PUT /ptin/applications/{id}` (only `PENDING_APPROVAL` / `ISSUANCE_FAILED`,
enforced in `PtinApplication.edit`) and a user's profile with `PUT /profile/users/{userId}`. Migration V7 folds
legacy `AUTHORIZER` rows into `ADMIN`.
A user may hold at most one PTIN application (any status, rejected included): `SubmitPtinApplicationService` returns 409 if one already exists.

Tokens carry `jti`/`iss` and are validated against the configured `security.jwt.issuer`.
`JwtTokenProvider.issueAccessToken` returns an `IssuedToken` so the advertised `expiresAt` cannot
drift from the token's own `exp`. Note that JWTs are **not** revoked on password change or reset —
an already-issued token stays valid until it expires.

### Persistence conventions

- Aggregate IDs are generated by the domain (e.g. `UserId.generate()`), never by Hibernate/DB
  identity — every JPA entity implements `Persistable<UUID>` with `isNew() == (createdAt == null)`
  so Spring Data chooses `persist()` over `merge()` correctly for pre-assigned identifiers.
- Soft delete: `deleted_at`/`deleted_by` columns + `@SQLRestriction("deleted_at is null")` on the
  entity, `markDeleted(...)` on `AuditableJpaEntity`. Auditing (`created_at/by`, `updated_at/by`) is
  wired via Spring Data JPA auditing (`JpaAuditingConfig`, `AuditorAwareImpl` pulling from the
  security context).
- Entities use Lombok (`@Getter` class-level; `@Setter` only on fields that legitimately mutate after
  creation — identity/creation-time fields like `userId`/`submittedAt` are deliberately left without
  a setter; `@NoArgsConstructor(access = AccessLevel.PROTECTED)` for the JPA no-arg constructor).
  All-args constructors that call the base class's `assignId(...)` stay hand-written since Lombok
  can't express that superclass interaction.
- Flyway migrations in `src/main/resources/db/migration`, `V<n>__description.sql` naming,
  `ddl-auto: validate` (schema is migration-owned, Hibernate never auto-generates DDL).

### API responses & errors

All controller responses wrap in `com.example.ptin.shared.web.ApiResponse<T>` (`success`, `data`,
`message`). `GlobalExceptionHandler` translates `DomainException` subclasses to their carried
`HttpStatus`, plus `MethodArgumentNotValidException` → 400, `AccessDeniedException` → 403,
`IllegalArgumentException` → 400, bad `sort` property → 400, unexpected exceptions → 500 (logged, generic message) — all as
`ApiResponse.failure(message)`. `GlobalExceptionHandler` extends `ResponseEntityExceptionHandler`, so framework errors (malformed
JSON 400, 405, 415, unknown path 404, ...) also use the envelope; without it they were forwarded to the unpermitted `/error` and
surfaced as a bodyless 401. TaxRIS error replies (bare `{"Result":{...}}`, e.g. code 904) are parsed by `ResTaxRis.parse`, so
the real code/message reaches `failureReason`.
