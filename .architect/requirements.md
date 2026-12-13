# Laraswift: requirements (iteration 2a: database)

Status: draft, 2026-12-13. Iteration 2 (database and auth) is split into 2a (database) and 2b (auth), as the user decided on 2026-12-13. Iteration 1 is in `iterations/01.md`.

## Goal

Laraswift is a Swift web framework that ports Laravel for Go (go.laravel.com v0.3.0) to Swift, on top of Hummingbird 2. It keeps the design rules of the Go version: no global state, the app in the context, explicit registration, typed config, startup checks, handlers that return responses, and Laravel wire compatibility. It uses Swift features where they are better than Go (macros, KeyPaths, Codable, structured concurrency).

Reference: `.architect/reference/laravel-go-survey.md`.

## Actors

- **App developer:** builds an application with Laraswift.
- **End user:** sends HTTP requests to that application (browser or API client).
- **Operator:** runs the binary (serve, console commands, migrations) and sets the environment.

## Scope (iteration 2a): "database"

1. **Connections:** one default connection from `DATABASE_URL`: `postgres://…` (PostgresNIO, with a connection pool) or `sqlite:path` and `sqlite::memory:` (SQLiteNIO). Config validates the URL. A boot check connects to the database. The app reaches the database through `request.db` and `app.db`; there is no global state.
2. **Raw SQL:** `?` placeholders with bound values (the driver dialect writes `$n` for Postgres). `select` into a `Decodable` type (snake_case columns), `selectOne`, `scalar` and `execute` (affected rows). Dates, UUIDs, decimals and JSON values map the same way on both drivers.
3. **Transactions:** `db.transaction { tx in … }` commits, or rolls back when the closure throws. Nested calls use savepoints. `afterCommit` callbacks run only after the outer commit.
4. **Query builder:** immutable, Laravel names. `where` (operators, `orWhere`, nested groups), `whereIn`, `whereNull`, `whereBetween`, `select`, `join` and `leftJoin`, `orderBy`, `groupBy`, `having`, `limit` and `offset`; `get`, `first`, `find`, `value`, `pluck`; aggregates (`count`, `min`, `max`, `sum`, `avg`, `exists`); `insert`, `insertGetId`, `update`, `delete`, `upsert`, `increment` and `decrement`.
5. **Models:** a `Model` protocol for `Codable` structs (no macro, columns are strings; D-011): table name (plural snake_case by default), an `id`, optional `created_at` and `updated_at` timestamps. `User.query(db)`, `find`, `findOrFail` (404), `create`, `save`, `delete`. Relationships: `belongsTo` and `hasMany`, loaded explicitly (eager), never by a hidden query.
6. **Migrations:** forward-only, registered in code (`registrar.migration`), run in name order, each in its own transaction, recorded in a `migrations` table, with a lock so that two processes cannot run them at the same time. A portable schema builder: create, alter and drop tables; the common column types (id, string, text, integer, bigInteger, boolean, decimal, double, date, timestamp, timestamps, json, uuid, foreignId); nullable, default and unique; indexes; foreign keys.
7. **Pagination:** `paginate(perPage:page:)` and `simplePaginate`, read from the request `page` query value, with Laravel's JSON shape and links for views.
8. **Commands:** `migrate`, `migrate:status` and `migrate:fresh` (drops all tables, then migrates; refused when APP_ENV is production unless `--force`).
9. **Validation:** the `unique` and `exists` rules. Rules that need the database are async (a contract change to the validation module).
10. **Testing:** `TestApp` uses SQLite in memory by default and runs the migrations at boot, so each test has a fresh database. A Postgres test suite runs against Docker when `DATABASE_TEST_URL` is set.
11. **Example app:** the users area uses a real `User` model, a migration and the query builder (it replaces the in-memory `UserStore`), plus a second model with `belongsTo`/`hasMany` (for example posts).

## Out of scope

- **Iteration 2b (auth):** the cache (memory store), rate limiting, the auth session guard, `Authenticatable`, `UserProvider`, abilities, login, logout and register pages in the example app, throttled login, and `session.regenerate()` and `invalidate()`.
- **Iteration 3 (background work):** queue (over swift-jobs), the worker, events and listeners (also model events), the scheduler, tasks and ticks, the redis/valkey cache, and the database session store.
- **Iteration 4 (frontend and messages):** Vite, Head and meta tags, view components, more view helpers, mail (log, Resend, SES), notifications and the HTTP client.
- **Inertia v3:** a separate plug-in package (`LaraswiftInertia`) that uses only the public `Package` hooks. After iteration 4, or earlier if the user asks.
- **Later:** an `@Model` macro and KeyPath queries; named and multiple connections; MySQL; read replicas; JSON-path, full-text and vector queries; unions; row locks; cursor pagination; deadlock retries; model hooks and events; relationships beyond belongsTo and hasMany; lazy loading; factories and seeders; schema dumps; `migrate:rollback` (migrations only go forward); `make:migration` and other generators; the remember-me cookie, password reset and email verification (they need mail); search; durable workflows; broadcasting and the Reverb server; feature flags; storage disks; social login; SMS; Slack; tracing; processes; the installer CLI; the dev reload stream.

## Constraints

- **Language:** Swift 6 language mode with strict concurrency. The local toolchain is Swift 6.4.2 (Xcode, macOS 27).
- **Platforms:** macOS 14 or later and Linux. Do not use Apple-only APIs (for example CommonCrypto) in the framework.
- **HTTP base:** Hummingbird 2.x and swift-service-lifecycle.
- **Packaging:** one SwiftPM package with one library target for each module (prefix `Laraswift`), the umbrella target `Laraswift` and the product `LaraswiftTestHarness` (D-004, D-007).
- **Public API style:** Laravel and Laravel-for-Go names in Swift form (`router.get`, `Response.json`, `abort(404)`, `session.flash`). Hummingbird types stay below this API.
- **Architect-first tooling:** the project Swift adapter is in `.architect/languages/swift/` (D-001, D-005 to D-008).
- **Wire compatibility:** payloads encrypted by PHP Laravel or Laravel for Go with the same `APP_KEY` must decrypt in Laraswift, and Laraswift payloads must decrypt there too. This also applies to cookies and signed URLs.
- **Not a 1:1 copy (user, 2026-12-13):** Laraswift follows Laravel's concepts, names and developer experience, but it does not copy Laravel exactly. When Swift has a better or simpler way, use it. Do not add work or complexity only to match a PHP detail. Keep the wire compatibility above, because it is already done and costs little.
- **No global state:** two apps in one process (for example, in parallel tests) must not share state.
- **Docker** is available locally. The Postgres tests use it; the normal test run uses SQLite in memory and needs no Docker.
- **Iteration 1 is done and approved.** Its 19 modules change only through `af reopen` (contract changes are logged in decisions.md).

## Key flows (iteration 2a)

Iteration 1 flows stay as the regression suite (`Tests/flows`).

1. **Migrate:** the operator runs `example migrate`. The pending migrations run in name order, each in a transaction, and are recorded. `migrate:status` lists them. A second `migrate` does nothing. A failing migration rolls back and stops the run.
2. **CRUD with models:** a handler creates a user with `User.create`, finds it with `User.find`, changes and saves it (`updated_at` changes), lists users with the query builder and pagination, and deletes one. `findOrFail` with an unknown id gives 404.
3. **Transaction:** a handler runs two writes in `db.transaction`. The second write throws, so neither write is stored. A nested transaction rolls back only its savepoint. An `afterCommit` callback runs only after the outer commit.
4. **Validation with the database:** a form post with an email that already exists fails the `unique` rule and redirects back with the error; a post with an unknown `team_id` fails `exists`.
5. **Relationships:** a page lists users with their posts loaded in two queries (no query for each user), and a post page shows its author (`belongsTo`).
6. **Feature test with a database:** a test boots `TestApp` with SQLite in memory, the migrations run, the test posts a form and asserts the row in the database (`assertDatabaseHas`).
7. **Boot with a bad database:** a malformed `DATABASE_URL` and a database that does not answer both give clear startup problems in the one BootError.

## Open questions

1. **Libraries (research phase):** PostgresNIO, SQLiteNIO and SQLKit (vapor) — activity under the 3-month rule, versions, Linux support (SQLiteNIO bundles SQLite?), and whether SQLKit's row decoding and dialects fit our builder or we only use the raw drivers.
2. **Type mapping:** how dates (timestamps with and without time zone), UUIDs, decimals and JSON decode the same way on both drivers.
3. **Relationship loading without a macro:** how a `Codable` struct carries loaded relations (for example an optional `posts: [Post]?` that the loader fills, or a separate result type). Decide in the design phase.
4. **Async validation rules:** change `Rule` checks to `async`, or add a separate async rule kind? (Design phase; contract change to validation.)
