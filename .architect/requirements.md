# Laraswift: requirements (iteration 1)

Status: scope confirmed by the user on 2026-12-13. Changed on 2026-12-13: plain HTML views and the package extension points are in iteration 1; Inertia is a plug-in package for a later iteration.

## Goal

Laraswift is a Swift web framework that ports Laravel for Go (go.laravel.com v0.3.0) to Swift, on top of Hummingbird 2. It keeps the design rules of the Go version: no global state, the app in the context, explicit registration, typed config, startup checks, handlers that return responses, and Laravel wire compatibility. It uses Swift features where they are better than Go (macros, KeyPaths, Codable, structured concurrency).

Reference: `.architect/reference/laravel-go-survey.md`.

## Actors

- **App developer:** builds an application with Laraswift.
- **End user:** sends HTTP requests to that application (browser or API client).
- **Operator:** runs the binary (serve, console commands, migrations) and sets the environment.

## Scope (iteration 1): "core HTTP app"

1. **Foundation:** `Env` (process environment and `.env` with `${VAR}`), typed `Config` (App, Server, Session, Log), and the `Options` / `App` kernel on Hummingbird. All startup errors are reported together. Services are kept in a type-keyed registry. The app is in the request context. Graceful shutdown uses swift-service-lifecycle.
2. **Routing:** a Laravel-style router over the Hummingbird router. It has `{param}` paths, verbs, groups (prefix, name, middleware, without, where), named routes, the web and api route files (api under `/api`), the health route and the fallback route.
3. **Requests and responses:** response helpers (text, json, html, redirect, back, created, noContent, withHeader, withStatus, withCookie, with(flash)), typed binding of JSON, form and query input to `Decodable`, and `onFinish`.
4. **Errors:** errors are values with a status (`abort`, `fail`), JSON or HTML is selected from `expectsJSON`, 5xx errors are hidden when debug is off, and errors are reported to the log.
5. **Default middleware:** Global (SecurityHeaders, TrustHosts, CORS, SpoofMethods, TrimStrings, ConvertEmptyStrings), Web (EncryptCookies, StartSession, ValidateCSRFToken) and API (empty). Remove, Replace and Without find a middleware by its type.
6. **Security primitives:** a Laravel-compatible encrypter (`APP_KEY` `base64:`, AES-256-CBC + HMAC and AES-256-GCM, previous keys), encrypted cookies (Laravel v2 HMAC prefix), sessions (cookie and memory stores, flash, old input, error bags), CSRF, signed URLs and bcrypt hashing.
7. **Validation core:** a `Validatable` protocol with KeyPath-based field rules, about 15 rules, a 422 JSON response, and a redirect back with old input for web routes.
8. **Console:** the app binary is also the CLI. It has a `Command` protocol and the built-in commands `serve`, `route:list` and `key:generate`.
9. **Testing harness:** an app for each test, an in-process client with cookies, chainable asserts (status, redirect, see, JSON) and the typed fake-slot pattern.
10. **Views (plain HTML):** server-side templates with automatic HTML escaping, dot-named views (`users.index`), layouts with blocks, partials, and a small set of helpers (`route`, `url`, `csrfField`, `old`, `error` and `errors`, `session`). Handlers return `Response.view("users.index", data)`. The engine is **LeafKit**, behind a small `ViewEngine` port, so another engine can be a plug-in package later. The helpers are Leaf custom tags. Error pages (`errors/404`, `errors/4xx`, `errors/5xx`) are views. Views are read from disk in debug mode and bundled as SwiftPM resources in production. View data shared for one request (`view.share`).
11. **Packages (extension points):** a `Package` protocol with `register(_ registrar:)`. The registrar has the same hooks as `Options`: routes, middleware (add to a group, replace, remove), views and view helpers, services, commands, error renderers, and startup checks. Package hooks run first, then the app hooks. A later Inertia package must be possible with these hooks only, with no change to the core.
12. **Example app:** a small skeleton app (like `laravel/go`) that uses all of the above, with HTML pages and a form. It is the end-to-end test bed.

## Out of scope (later iterations)

- **Iteration 2 (database and auth):** Postgres and SQLite drivers, raw SQL, transactions, the query builder, the `Model` protocol and macro, forward-only migrations, the schema builder, pagination, `migrate` commands, the cache (memory store), rate limiting, the auth session guard, `Authenticatable`, `UserProvider`, abilities, and the `unique` and `exists` rules.
- **Iteration 3 (background work):** queue (over swift-jobs), the worker, events and listeners, the scheduler, tasks and ticks, the redis/valkey cache, and the database session store.
- **Iteration 4 (frontend and messages):** Vite, Head and meta tags, view components, more view helpers, mail (log, Resend, SES), notifications and the HTTP client.
- **Inertia v3:** a separate plug-in package (`LaraswiftInertia`) that uses only the public `Package` hooks: a middleware, a response helper, shared props, and a root view. Not in the core. After iteration 4, or earlier if the user asks.
- **Later:** MySQL, read replicas, relationships beyond belongsTo and hasMany, factories and seeders, schema dumps, search, durable workflows, broadcasting and the Reverb server, feature flags, storage disks (local, S3), password reset, email verification, social login, SMS, Slack, tracing, processes, the `laravel` installer CLI, the dev reload stream, and generators other than `make:command`.

## Constraints

- **Language:** Swift 6 language mode with strict concurrency. The local toolchain is Swift 6.4.2 (Xcode, macOS 27).
- **Platforms:** macOS 14 or later and Linux. Do not use Apple-only APIs (for example CommonCrypto) in the framework.
- **HTTP base:** Hummingbird 2.x and swift-service-lifecycle.
- **Packaging:** one SwiftPM package with one library target for each area and an umbrella `Laraswift` target (proposed; decide in the design phase).
- **Public API style:** Laravel and Laravel-for-Go names in Swift form (`router.get`, `Response.json`, `abort(404)`, `session.flash`). Hummingbird types stay below this API.
- **Architect-first tooling:** `af` has no Swift language adapter. We build one in this project (`.architect/languages/swift/`) before `af init`, `af scaffold` and `af verify` can run. The Swift module ids are not decided yet.
- **Wire compatibility:** payloads encrypted by PHP Laravel or Laravel for Go with the same `APP_KEY` must decrypt in Laraswift, and Laraswift payloads must decrypt there too. This also applies to cookies and signed URLs.
- **Not a 1:1 copy (user, 2026-12-13):** Laraswift follows Laravel's concepts, names and developer experience, but it does not copy Laravel exactly. When Swift has a better or simpler way, use it. Do not add work or complexity only to match a PHP detail. Keep the wire compatibility above, because it is already done and costs little.
- **No global state:** two apps in one process (for example, in parallel tests) must not share state.
- **Docker** is available locally for Postgres and Redis in later iterations.

## Key flows (iteration 1)

1. **Boot:** the developer calls `Laraswift.run(options)`. The app reads `.env` and the environment, builds the config, registers the routes and middleware, and runs the checks. If a check fails, the app prints all the errors and stops before it accepts requests. If all checks pass, it serves on `127.0.0.1:8000`.
2. **Web request:** a browser sends GET `/`. The request goes through the global middleware, the web group (cookies, session, CSRF) and the route middleware to the handler. The handler returns a response. The session is saved, the response is sent, and the request is logged.
3. **Form post with validation:** a browser sends a form POST with a CSRF token. Validation fails, so the app redirects back with errors and old input in the flash. A JSON client that sends the same request gets a 422 response with `{message, errors}`.
4. **API request:** a client sends GET `/api/version`. The route has no session and no cookies, and the app returns JSON.
5. **Error:** a handler throws or returns `abort(404)`. The app selects JSON or HTML. A 5xx error is reported, and its details are hidden when debug is off.
6. **Console command:** the operator runs `app route:list`. The app builds with the same options and runs the command instead of the server.
7. **Feature test:** a test builds an app, sends requests with the in-process client, and asserts the status, the body and the session.
8. **HTML page:** a browser sends GET `/users/create`. The handler returns a view. The view extends a layout, prints escaped data, a CSRF field, old input and validation errors from the session. A request for a missing page gets the `errors/404` view.
9. **Package:** the app lists a package in `Options.packages`. At startup the package adds a route, a middleware to the web group and a view namespace. The app's own options can override them.

## Open questions

Decided on 2026-12-13: the first slice is the core HTTP app, the Swift adapter goes in this project, the platforms are macOS 14+ and Linux, and the API uses Laravel names in Swift style.

1. **App context design:** an explicit `context` parameter (Hummingbird `RequestContext`), `@TaskLocal` values, or both? (Design phase.)
2. **AES-256-CBC source on Linux and macOS:** `_CryptoExtras` from swift-crypto, BoringSSL, or a small own implementation over AES block functions? (Research phase, with a test.)
3. ~~Template engine~~ Decided on 2026-12-13: **LeafKit** (`vapor/leaf-kit`). The research phase records its evidence and checks HTML escaping, custom tags and use without Vapor. If LeafKit needs a change, we send a pull request upstream instead of a fork.
