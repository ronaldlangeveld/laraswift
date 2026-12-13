# Laravel for Go (go.laravel.com v0.3.0): survey for the Swift port

Date: 2026-12-13. Source: the `laravel/go` app skeleton and the `go.laravel.com` v0.3.0 module (about 121k lines of Go in 60 packages, 71 docs). Five read-only survey agents read the docs and skimmed the source. This file is a summary. Use the Go docs as the source of truth for details.

## Size of the framework, by area (lines of Go, without tests)

| Area | Packages (lines) |
|---|---|
| Core and HTTP | root, config (2.5k), web (6.9k), routing (2.0k), middleware (1.5k), session (0.9k), cookie, urls (0.7k), rate, crypt (0.6k) |
| Database | db (14.2k), model (6.5k), factory (1.8k), pagination (1.0k), search (4.3k), schema |
| Background work | queue (6.5k), workflow (4.2k), schedule (1.8k), task, event, broadcast (1.0k), redis, cache (2.1k), feature, lottery, process (1.2k) |
| Auth and support | auth (2.7k), validation (7.4k), hash, storage (2.2k), log, tracing, date, str, number, numeric |
| Frontend and messages | view (1.5k), inertia (1.7k), vite, head (1.2k), mail (2.4k), notification, slack (1.8k), sms, httpclient (2.2k) |
| Tooling | console (2.6k), laraveltest (2.1k), webtest (3.7k), and one `*test` fake package for each subsystem |
| Internal | internal (9.0k): scope, reverb (Pusher-protocol server), views, reload, aws (SigV4), and more |

## Main design rules of Laravel for Go

These rules are different from PHP Laravel. They fit Swift well.

1. **No global state.** There are no facades and no service container. The app is in the context of each request, job, command and test. Each test builds its own app and can run in parallel.
2. **Explicit registration.** Jobs, listeners, commands, migrations, seeders, features and workflows are put in lists. Nothing is discovered at run time.
3. **One declarative `Options` value.** `bootstrap.Options()` returns routes, middleware, drivers, migrations, commands, schedule, listeners, jobs and services. `laravel.Run(options)` builds the app.
4. **Startup checks.** The app collects all configuration errors (bad env values, duplicate routes, missing stores, duplicate services) and shows them together before it accepts requests.
5. **Typed config.** A typed `Config` struct is built from the environment and `.env`. There is no `config('a.b')`.
6. **Handlers return a response value.** `func(r *Request) *Response`. Errors are values (`web.Fail(err)`, `web.Abort(404)`). An error gets its status from a `StatusCode()` method. A panic becomes a 500.
7. **Services by type.** The app builds a `Services` struct one time. Code gets it with `services.From(ctx)`.
8. **Transaction-aware side effects.** Jobs, events, broadcasts and workflows that start in a database transaction wait for the commit. A rollback drops them.
9. **Laravel wire compatibility.** `APP_KEY` (`base64:`), encrypted payloads (`{iv, value, mac, tag}`, AES-256-CBC + HMAC by default), the cookie HMAC prefix and the pagination JSON are the same as in PHP Laravel.
10. **Typed fakes.** Each subsystem has a fake that goes into a typed slot of one app, for example `mailtest.New(client)`. Tests do not change globals.

## Area summaries

### Core and HTTP
- `Options` fields: `Config`, `Configure`, `Packages`, `Routes{Web, API, APIPrefix, Bare, Health, Channels}`, `Middleware`, `Errors`, `Views`, `Services`, `Register`, `Drivers`, `Migrations`, `Commands`, `Jobs`, `Listeners`, `Schedule`, and more.
- Packages implement `Register(*Registrar) error`. The Registrar has the same hooks as `Options`. Package hooks run first, then the app hooks.
- `Env` reads the process environment and `.env` (with `${VAR}` interpolation). Parse errors are collected.
- Router: `Get/Post/Put/Patch/Delete/Any/Match`, `Resource`, `Singleton`, `Redirect`, `View`, `Inertia`, `Fallback`. Groups: `Prefix`, `Name`, `Domain`, `Middleware`, `Without`, `Where`, `Limits`, `Timeout`. Paths use `{id}`, `{path...}`, `{year?}` and `{post:slug}` (model binding). A more specific route wins.
- Route defaults: 30 s timeout, 2 MiB body, 16 MiB uploads, 1000 fields, 20 files.
- Middleware is a struct with `Handle(r, next)`. There are three stacks: Global (`SecurityHeaders`, `TrustHosts`, `HandleCORS`, `SpoofMethods`, `TrimStrings`, `ConvertEmptyStrings`), Web (`EncryptCookies`, `StartSession`, `ValidateCSRFToken`) and API (empty). The Remove, Replace and Without operations find a middleware by its type.
- Kernel order: trusted proxies, request ID, trailing slash, health route, global middleware, router, group middleware, route middleware, handler. After the handler: error rendering, `OnFinish` callbacks, request log.
- Request: typed binding (`Bind`, `Validate`, `Query`, `JSON`), nested form keys, `Upload`, `Session()`, `User[U]()`, `OnFinish`, `Background`.
- Response: `Text`, `HTML`, `JSON`, `Created`, `NoContent`, `Redirect`, `RedirectRoute`, `Back`, `View`, `File`, `Download`, `Stream`, plus `.WithStatus/.WithHeader/.WithCookie/.With(flash)/.WithInput/.WithErrors`.
- Errors: JSON or HTML is chosen from `ExpectsJSON`. A 5xx error is reported and hidden when debug is off. Error views are `errors/404.html`, `errors/4xx.html`.
- Session: a dot-path JSON bag, flash, old input, error bags, `Regenerate`, `Invalidate`. Store drivers: cookie (default), memory, file, database, redis.
- CSRF: first `Sec-Fetch-Site`, then `_token` or the `X-CSRF-TOKEN` and `X-XSRF-TOKEN` headers. The middleware sets the `XSRF-TOKEN` cookie.
- urls: `Route`, `To`, `SignedRoute`, `TemporarySignedRoute`, and the `ValidateSignature` middleware.
- rate: a token bucket in the cache, with `X-RateLimit-*` and `Retry-After` headers.
- Shutdown: SIGTERM, with a 20 s wait for requests, ticks and background work.

### Database
- `db.From(ctx)` gives the current transaction, a named connection or the default connection. The drivers are Postgres, MySQL/MariaDB and SQLite, selected by the `DATABASE_URL` scheme. Read replicas use sticky writes.
- Raw SQL with `?` placeholders (`$n` on Postgres). `Select[T]`, `SelectOne[T]`, `Exec` and `Cursor`. Rows map to struct fields in snake_case.
- `Transaction(ctx, fn)` uses savepoints when calls are nested, and has `AfterCommit` and deadlock retries.
- The query builder is immutable. It has a large clause set (where*, JSON paths, full text, vectors, joins, unions, upsert, locks) and `Paginate`, `SimplePaginate` and `CursorPaginate`.
- Models are plain structs that need an `ID` field. The default table name is the plural snake_case of the type name. Writes go through free functions (`model.Create(ctx, &u)`), not active-record methods. Hooks: `Creating`, `Updating`, `Deleting`. Events: `Created[M]`, `Updated[M]`, `Deleted[M]`. Column names are checked against the struct.
- Relationships are declared in struct tags (all Eloquent kinds, including morphs). Eager loading only, so there are no hidden queries.
- Migrations only go forward (no `down`). They are listed in code and run in one transaction each, with a lock. The schema builder is portable. Schema dumps are embedded in the binary.
- Seeders, factories (`factory.New(func(fake) T)` with states, sequences and relations) and Laravel-compatible pagination JSON.
- Search, like Scout: engines are database, Meilisearch, Typesense and Turbopuffer, with optional embeddings.

### Background work
- A job is a struct with `Handle(ctx) error`. It is registered in a list and sent as a JSON envelope (which carries the trace and log context). Options: tries, backoff, timeout, queue, delay. Control is done by returned errors (`Release`, `Delete`, `Fail`). Chains and batches are supported.
- Queue drivers: database (default), redis, sqs, sync, discard. The worker command is `queue:work`, plus 12 other `queue:*` commands.
- Durable workflows replay a journal. Each step result is recorded. A sleep or wait stops the run, and a delayed job continues it later. The journal uses 5 tables.
- Tasks: in-memory concurrency helpers. Ticks: interval timers in the process.
- The scheduler has a fluent API and uses cron. It runs from `schedule:run` every minute, in UTC. Cache locks give `WithoutOverlapping` and `OnOneRunner`.
- Events run synchronously, after the commit. `ListenQueued` sends a listener to the queue.
- Broadcasting: public, private and presence channels. The framework includes its own Pusher-protocol websocket server (Reverb).
- Cache stores: memory, database, redis, failover. Typed values in JSON, locks, `Flexible` and `Memo`.
- Also feature flags, lottery and external processes.

### Auth and support
- `Authenticatable` (identifier, password hash, remember token). The `UserProvider` (`Users[U]`) finds and updates users. There is one session guard. Stateless guards are functions written by the app.
- A session fingerprint (HMAC of the password hash) logs out other sessions when the password changes. The remember cookie lasts 400 days.
- Authorization: an `Ability[U]` is a function. There are no gates and no `before` hooks.
- Password reset tokens are kept in the cache. Email verification uses signed URLs. Social login supports Google, GitHub and Microsoft, plus custom OAuth2 providers with PKCE.
- Hashing is bcrypt only (`$2y$`, 12 rounds).
- Validation: a typed struct plus a `Rules()` method with `rule.Field(&f.X, rules...)`. About 70 rules. Errors give a 422 JSON response, or a redirect back with old input. Messages are in English only.
- Storage disks: local, public and S3 (the S3 client is hand-written with SigV4).
- Logging with slog, request IDs and channels. Tracing with OpenTelemetry, with automatic spans in all areas.
- A clock in the context allows time travel in tests. Also `date.Date`, `numeric.Decimal`, string helpers and number helpers.

### Frontend, messages and tooling
- Views use Go `html/template` with dot-named files, layouts, components and about 40 helper functions. Views are embedded in production and read from disk in debug mode.
- Inertia v3 is native, with all prop wrappers (Defer, Lazy, Optional, Always, Merge, Once, Scroll, Live), partial reloads, a 409 response when the version changes, and optional SSR.
- Vite: a manifest reader and the `public/hot` dev-server file.
- Head and meta tags have six merge layers, and there are JSON-LD types.
- Mail: Resend, SES, log and failover transports (no SMTP). Typed mailables, mail components, and a generated plain-text part.
- Notifications are sent to mail, SMS (Telnyx) and Slack (Block Kit, OAuth, interactions).
- The HTTP client has retries, hooks and fakes.
- Testing: `tests.New(t)` builds an app for each test, with an in-process client (cookies, `ActingAs`, time travel), chainable asserts and a `RefreshDatabase` transaction for each test.
- Console: the app binary is also the CLI. A `Command` protocol and terminal UI helpers. Generators are only `make:command`, `make:job` and `make:migration`.
- Dev: `laravel dev` runs the server, the queue worker and Vite, with a reload stream. Deploy: one binary, plus `public/` and `storage/`.

## Swift mapping: first view (each item needs research)

| Need | Candidate | Note |
|---|---|---|
| HTTP server, router, middleware, lifecycle | Hummingbird 2, swift-service-lifecycle | Given by the user. Hummingbird uses `:id` paths, so our router must convert `{id}`. |
| App in context | Hummingbird `RequestContext` + `@TaskLocal` | Design decision. |
| Crypto | swift-crypto (AES-GCM, HMAC, SHA) | **Risk:** swift-crypto has no public AES-CBC. Laravel's default cipher is AES-256-CBC. |
| bcrypt | hummingbird-auth / swift-bcrypt | Verify `$2y$` support. |
| Postgres, MySQL, SQLite | PostgresNIO, MySQLNIO, SQLiteNIO, SQLKit | Fluent does not match the Go model design. |
| Model metadata | Swift macros (`@Model`), Codable, KeyPaths | Replaces Go struct tags and reflection. |
| Validation | Decodable + KeyPath rules, maybe a result builder | Rules must be `async throws` (`unique`, `exists`). |
| Queue | swift-jobs | We must add a Laravel-style dispatch layer, chains, batches and a failed-jobs table. |
| Redis | valkey-swift | RediStack is only maintained. |
| Websockets | hummingbird-websocket | The Reverb server is a large item. |
| Templates | Mustache, Leaf, Elementary, or our own | Open decision. Go uses contextual escaping. |
| CLI | swift-argument-parser | Terminal UI helpers are our own work. |
| HTTP client | AsyncHTTPClient | |
| Testing | HummingbirdTesting, Swift Testing | |
| Logging, tracing | swift-log, swift-distributed-tracing, swift-otel | |
| S3 | Soto S3 or our own SigV4 | |

## Parts that cannot be ported directly

- **Generic methods and reflection.** Swift has no reflection to discover types or read struct tags. Use macros and explicit registration.
- **`runtime.Goexit` in workflows.** A workflow run must stop by throwing a control-flow error.
- **`context.Context` everywhere.** Use an explicit context parameter or `@TaskLocal` values.
- **Go `html/template` contextual escaping.** No Swift template engine does this.
