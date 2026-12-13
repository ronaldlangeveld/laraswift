# Research: build vs. library (iteration 1)

Policy (user decision, 2026-12-13): no minimum number of stars. The last commit on the default branch must be within 3 months, and the license must be permissive. In blueprint.json: `libraryPolicy.minStars = 0`, `maxMonthsSinceRelease = 3`. deps.dev has no commit dates for Swift repositories, so `af libs check` cannot apply the 3-month rule. Check it with the GitHub API: `gh api repos/<owner>/<repo>/commits/<default branch>`.

Last commit on the default branch (2026-12-13; the cutoff is 2026-09-13):

| Library | Last commit |
|---|---|
| hummingbird-project/hummingbird | 2026-11-29 |
| swift-server/swift-service-lifecycle | 2026-11-23 |
| apple/swift-log | 2026-12-09 |
| apple/swift-crypto | 2026-12-11 |
| hummingbird-project/hummingbird-auth | 2026-11-26 |
| vapor/leaf-kit | 2026-11-10 |
Evidence date: 2026-12-13. Stars and licenses from `af libs check --registry git`. Last push and latest release from the GitHub API, because deps.dev has no dates for these repositories.

## Summary

| Capability | Decision | Enters the architecture as |
|---|---|---|
| HTTP server, router, middleware, test client | Hummingbird 2 (given) | framework (app layer, below our API) |
| Startup and graceful shutdown | swift-service-lifecycle | framework (comes with Hummingbird) |
| Logging | swift-log | direct use (logger port in our kernel) |
| Crypto (AES-CBC, AES-GCM, HMAC, SHA) | swift-crypto (`Crypto`, `CryptoExtras`) | direct use in the encryption module only |
| bcrypt | `HummingbirdBcrypt` (hummingbird-auth) + our `$2y$` wrapper | direct use in the hashing module only |
| View templates | LeafKit (user decision, D-002) | behind a `ViewEngine` port; implementation module only |
| `.env` and typed config | build | core |
| Console argument parsing | build (small) | core |
| Router facade, middleware groups, sessions, cookies, CSRF, signed URLs, validation, errors | build | core (Laravel semantics) |
| Form decoding (`application/x-www-form-urlencoded`) | Hummingbird `URLEncodedFormDecoder` (to verify in design) | inside the request-binding module |
| CORS | Hummingbird `CORSMiddleware` (wrapped) | inside the default middleware module |
| Test runner | Swift Testing (toolchain) + HummingbirdTesting | tests only |

## HTTP server and routing

Need: an HTTP server, router, middleware chain, request context and in-process test client.
Classification: generic (framework, given in the goal).

```
✓ hummingbird-project/hummingbird ★1.9k  Apache-2.0  last push 2026-12-11  latest 2.29.0 (2026-11-19)
✓ swift-server/swift-service-lifecycle ★546  Apache-2.0  last push 2026-11-25  latest 2.13.0 (2026-10-14)
```

Decision: Hummingbird 2.x, with swift-service-lifecycle.
Why: the user chose Hummingbird. It is active (release three weeks ago) and contains the router, middleware, `RequestContext`, cookies, CORS, the form decoder and `HummingbirdTesting`. Our Laravel-style API wraps it. Hummingbird types stay below our public API (requirements.md, Constraints).
Enters the architecture as: framework. Only the kernel, routing, request and response, and middleware modules use it.

## Logging

```
✓ apple/swift-log  ★4.1k  scorecard 5.9  Apache-2.0  last push 2026-12-09  latest 1.18.0 (2026-12-09)
```

Decision: swift-log. It is the standard logging API on the server, and Hummingbird already uses it.

## Cryptography

Need: Laravel-compatible encryption (AES-256-CBC + HMAC-SHA256 is Laravel's default; AES-256-GCM), HMAC-SHA256 and HMAC-SHA1 for cookie prefixes and signed URLs, random bytes. Must run on Linux (no CommonCrypto).
Classification: generic.

```
✓ apple/swift-crypto         ★1.7k  scorecard 5.7  Apache-2.0  last push 2026-12-11  latest 5.2.0 (2026-11-24)
! krzyzanowskim/CryptoSwift  ★11k   scorecard 3.1  no license declared (deps.dev)
```

Decision: swift-crypto. `Crypto` gives AES-GCM, HMAC and SHA. `CryptoExtras` gives `AES._CBC` (PKCS#7 padding, BoringSSL on all platforms).
Why: Apple-maintained, the same API on macOS and Linux, and constant-time code from BoringSSL. CryptoSwift is pure Swift (slower, not constant-time in all paths) and its license is not declared on deps.dev.
Test (2026-12-13, `scratchpad/cbc-spike`): a Laravel-format payload (`{iv, value, mac, tag}`, MAC = HMAC-SHA256 of base64(iv) + value) was made with the `openssl` CLI and Python. Swift checked the MAC and decrypted it. Then `openssl` decrypted a Swift payload. Both directions passed. PHP is not installed, so a fixture made by real Laravel is still needed in the encryption tests.
Note: `AES._CBC` has an underscore name (SPI-style), so it can change in a major release. Keep it inside the encryption module.
Enters the architecture as: direct use, only in the encryption module.

## Password hashing (bcrypt)

Need: bcrypt that reads and writes Laravel's `$2y$` hashes, cost 12 by default.
Classification: generic.

```
! hummingbird-project/hummingbird-auth  ★53  Apache-2.0  53 stars (< 500)  last push 2026-12-01  latest 2.5.0 (2026-09-27)
```

Decision: the `HummingbirdBcrypt` product of hummingbird-auth, with our own wrapper.
Why the warning is acceptable: the Hummingbird team maintains it, with a release three months ago. The `HummingbirdBcrypt` target is small: an OpenBSD bcrypt in C plus a Swift API.
Found in the source: the C code accepts only `$2a$` and `$2b$`, and it writes `$2b$`. `$2y$` (PHP) and `$2b$` are the same algorithm. Our wrapper changes the prefix: `$2y$` to `$2b$` before `verify`, and `$2b$` to `$2y$` after `hash`. We can also send a pull request upstream for `$2y$`. bcrypt blocks a thread, so the wrapper runs it on `NIOThreadPool`.
Rejected: our own bcrypt in Swift (security-sensitive code that we would have to maintain).
Enters the architecture as: direct use, only in the hashing module.

## View templates

Need: HTML templates with escaping by default, layouts and blocks, partials and custom helpers, on Hummingbird without Vapor.
Classification: generic. Decision by the user (D-002).

```
! vapor/leaf-kit                     ★56   MIT         56 stars (< 500)  last push 2026-11-10  latest 1.14.3 (2026-07-23)
! hummingbird-project/swift-mustache ★85   Apache-2.0  85 stars (< 500)  (not chosen)
```

Decision: LeafKit.
Why the warning is acceptable: the user chose it, and we can send pull requests upstream. The Vapor organisation maintains it (release five months ago).
Found in the source:
- It depends only on swift-nio. It does not need Vapor.
- `#(...)` output is HTML-escaped by default (`LeafSerializer` calls `htmlEscaped()`). The output of a custom tag is also escaped, unless the tag conforms to `UnsafeUnescapedLeafTag`. `#unsafeHTML(...)` prints raw HTML. Our `csrfField` tag must be an `UnsafeUnescapedLeafTag`.
- Custom helpers are `LeafTag` values that we pass to `LeafRenderer(tags:)`.
- `LeafRenderer` returns `EventLoopFuture` values. We wrap them with `.get()` in async code.
- `userInfo` is `[AnyHashable: Any]`, which is not `Sendable`. We expect warnings or `@unchecked Sendable` glue in Swift 6 mode. This is a candidate for an upstream pull request.
- Our view data must convert to `LeafData`. We expect to convert through `Encodable`.
Enters the architecture as: behind a `ViewEngine` port. Only the LeafKit implementation module imports LeafKit.

## Configuration and `.env`

Need: read the process environment and `.env` with `${VAR}` interpolation and quoting, typed getters, all parse errors collected and reported together at startup.
Classification: generic, but the semantics are Laravel's.

```
✓ apple/swift-configuration  ★830  Apache-2.0  last push 2026-12-09  latest 1.6.0 (2026-12-07)
```

Decision: build.
Why: swift-configuration can read a `.env` file (`EnvironmentVariablesProvider`), but the source has no `${VAR}` interpolation and no collection of errors. It also brings swift-system, swift-collections and swift-service-lifecycle. A `.env` parser with these semantics is about 200 lines. We can add a swift-configuration provider as a package later.

## Console argument parsing

Need: `app <command> [arguments] [--option=value] [-v]` for commands that the app and packages register at run time.
Classification: generic, small.

```
✓ apple/swift-argument-parser  ★3.8k  scorecard 6.7  Apache-2.0  last push 2026-11-30  latest 1.8.2 (2026-06-04)
```

Decision: build a small parser (about 150 lines).
Why: argument-parser declares commands as static `ParsableCommand` types with property wrappers. Laraswift commands are values in a registry that packages fill at run time (like Go's `flag.FlagSet`). The two models do not fit well. Our commands declare their arguments and options as data.

## Built from scratch (core)

Router facade (`{param}` paths, names, groups), middleware groups (Global, Web, API) with remove and replace by type, `Options`, packages and startup checks, request binding, response helpers, error rendering, sessions and stores, encrypted cookies (Laravel v2 prefix), CSRF, signed URLs, the validation core, view helpers as Leaf tags, the test harness and fakes. These are what Laraswift is. No library gives Laravel's semantics.

## Not needed in iteration 1

multipart-kit (file uploads are deferred), swift-collections (ordered error bags are a small array), JWT, database drivers, Redis.

---

# Iteration 2a: database (2026-12-13)

Policy: the last commit on the default branch must be within 3 months (after 2026-09-13). Source read by a research agent (Sonnet) from shallow clones; no builds.

| Library | Last commit | Release | License | Policy | Decision |
|---|---|---|---|---|---|
| vapor/postgres-nio | 2026-11-23 | 1.33.3 (2026-11-07) | MIT | ✓ | **use** |
| vapor/sqlite-nio | 2026-12-08 | 1.13.3 (2026-12-08) | MIT | ✓ | **use** |
| vapor/sql-kit | 2026-07-17 | 3.36.0 (2026-04-14) | MIT | ✗ | reject |
| vapor/postgres-kit | 2026-09-24 | 2.17.0 (2026-09-24) | MIT | ✓ | reject (needs sql-kit, async-kit) |
| vapor/sqlite-kit | 2026-06-19 | 4.5.2 (2024-05-29) | MIT | ✗ | reject |
| groue/GRDB.swift | 2026-11-30 | 7.12.1 | MIT | ✓ | reject (SQLite only; system libsqlite3 on Linux) |

## Findings

- **postgres-nio:** tools 6.2 (Swift 6.2+, which we use). `PostgresClient` is a `Sendable` connection pool and a swift-service-lifecycle `Service` (`run()` once, in the service group). `withConnection` and `withTransaction` (BEGIN/COMMIT/ROLLBACK, no savepoints). Bindings are `$n` (`PostgresQuery` interpolation or `PostgresBindings`); no `?`. Rows decode cell by cell or as tuples; there is no whole-row `Decodable` decoder. Types: `Date` ↔ timestamptz (µs), `UUID` ↔ uuid, `Decimal` ↔ numeric, Codable ↔ jsonb. No URL initializer for the configuration.
- **sqlite-nio:** tools 6.1. Bundles SQLite 3.53.0 (prefixed symbols), so Linux needs no system package. `SQLiteConnection` is `Sendable`; every call runs on `NIOThreadPool`. `?` placeholders with `[SQLiteData]` (integer, float, text, blob, null). A `.memory` database is visible to one connection only. The default busy handler retries for ever: set `PRAGMA busy_timeout`. No transaction helper.
- **sql-kit and the kits:** still EventLoop/EventLoopFuture-shaped; the kits depend on the deprecated async-kit; sqlite-kit is on tools 5.8; raw SQL has no `?`; the schema data types are too thin for a portable builder (no boolean, uuid, json, decimal, double, date). Our own Laravel-style builder replaces it anyway.

## Build vs library

- **Library:** the two drivers (connections, pooling, wire protocol, SQLite engine).
- **Build (our code):** the `?` → `$n` translation, a row decoder from PostgresRow/SQLiteRow into `Decodable` (snake_case), savepoint nesting, migration locks (Postgres `pg_advisory_lock` on one leased connection; SQLite `BEGIN IMMEDIATE`), DATABASE_URL parsing, a serialized SQLite connection (an actor, one writer), the type mapping per dialect, the query builder and the schema builder.

## Type mapping proposal (design phase decides)

| Swift | Postgres | SQLite |
|---|---|---|
| `Date` | timestamptz | TEXT, ISO 8601 UTC with fractions (sorts correctly; avoids mixed REAL/TEXT values) |
| `UUID` | uuid | TEXT (lowercase) |
| `Decimal` | numeric | TEXT (exact) |
| `Bool` | boolean | INTEGER 0/1 |
| nested `Codable` | jsonb | TEXT (JSON) |
| `Int` | bigint | INTEGER |

## Risks

1. The `PostgresClient.run()` lifecycle: the pool must run in the kernel's service group; queries fail when it is not running.
2. SQLite has one writer: serialize the connection, set `busy_timeout`, and use a file (not `.memory`) when a test needs more than one connection.
3. The row decoder, savepoints and locks are our code: each needs integration tests on real Postgres (Docker) and real SQLite.
