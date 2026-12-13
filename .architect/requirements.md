# Laraswift: requirements (iteration 2b: auth)

Status: draft, 2026-12-13. Iteration 2 was split into 2a (database, done; `iterations/02a.md`) and 2b (auth). Iteration 1 is in `iterations/01.md`.

User decisions for 2b (2026-12-13): authorization with typed ability functions (no gates or policies); the session guard only (API tokens later; a Guard protocol lets apps add their own); a memory cache store and a database cache store; a session fingerprint that logs out other sessions after a password change.

## Goal

Laraswift is a Swift web framework that ports Laravel for Go (go.laravel.com v0.3.0) to Swift, on top of Hummingbird 2. It keeps the design rules of the Go version: no global state, the app in the context, explicit registration, typed config, startup checks, handlers that return responses, and Laravel wire compatibility. It uses Swift features where they are better than Go (macros, KeyPaths, Codable, structured concurrency).

Reference: `.architect/reference/laravel-go-survey.md`.

## Actors

- **App developer:** builds an application with Laraswift.
- **End user:** sends HTTP requests to that application (browser or API client).
- **Operator:** runs the binary (serve, console commands, migrations) and sets the environment.

## Scope (iteration 2b): "auth"

1. **Cache:** a `Cache` with Laravel names: `get`, `put` (with a lifetime), `add` (only when missing), `forget`, `has`, `increment`, `remember` (compute and store when missing), `flush`. Values are `Codable`. Two stores: memory (one process, tests) and database (a `cache` table, so that several processes share it). Time comes from the app `WallClock`, so tests can move time.
2. **Rate limiting:** a `RateLimiter` over the cache (`attempt`, `hit`, `tooManyAttempts`, `remaining`, `availableIn`, `clear`), and a `Throttle` middleware with named limits (for example 60 requests a minute for each user or IP). Over the limit: 429 with `Retry-After`, `X-RateLimit-Limit` and `X-RateLimit-Remaining`; a JSON client gets JSON, a browser gets the error view.
3. **Sessions:** `session.regenerate()` (a new id, the data stays, against session fixation) and `session.invalidate()` (a new id, no data, a new CSRF token). A contract change to the session module.
4. **Authentication:** an `Authenticatable` protocol (an identifier and a password hash) and a `UserProvider` protocol (find by id, find by credentials), with a provider for a `Model`. A session guard: `attempt(credentials)`, `login(user)` (regenerates the session), `logout()` (invalidates it), `request.user`, `request.isAuthenticated`. Passwords use the existing bcrypt hashing; a hash with an old cost is rehashed after a correct login.
5. **Session fingerprint:** a logged-in session stores an HMAC of the password hash (with the APP_KEY). When the password changes, every other session fails the check and is logged out; the current session gets the new fingerprint.
6. **Middleware:** `Authenticate` (a guest gets a redirect to the `login` route and the app remembers the intended URL; a JSON client gets 401) and `RedirectIfAuthenticated` (a logged-in user who opens the login page goes to the home route).
7. **Authorization:** an `Ability` is a typed function of the user and a resource that returns allow or deny. `request.authorize(ability, resource)` throws 403; `request.can(ability, resource)` returns a Bool; a view helper shows or hides links.
8. **Login throttling:** 5 failed attempts for one email and IP in one minute lock that pair for the rest of the minute, with "Too many login attempts. Please try again in N seconds."
9. **Testing:** `TestApp.actingAs(user)`, `assertAuthenticated()`, `assertGuest()`, and the cache uses the test clock.
10. **Example app:** register, login and logout pages; the users area and post editing need a login; only the author can edit a post (an ability); a throttled login; an API route with a rate limit.

## Out of scope

- **Later in auth:** API tokens (a Sanctum-like token guard), the remember-me cookie, password reset and email verification (they need mail, iteration 4), password confirmation pages, social login, two-factor authentication, gates and policies.
- **Iteration 3 (background work):** queue (over swift-jobs), the worker, events and listeners (also model events), the scheduler, the redis/valkey cache store, and the database session store.
- **Iteration 4 (frontend and messages):** Vite, Head and meta tags, view components, more view helpers, mail, notifications and the HTTP client.
- **Inertia v3:** a separate plug-in package. After iteration 4, or earlier if the user asks.
- **Later (from 2a):** the @Model macro, MySQL, named connections, read replicas, havingRaw, unions, row locks, cursor pagination, model events, factories and seeders, rollbacks and generators.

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
- **Iterations 1 and 2a are done and approved.** Their 29 modules change only through `af reopen` (contract changes are logged in decisions.md).
- **Models are Codable structs without a macro** (D-011); the database is the opt-in `DatabasePackage` (D-013). Auth follows the same opt-in package pattern.

## Key flows (iteration 2b)

Iterations 1 and 2a flows stay as the regression suite (`Tests/flows`).

1. **Register:** a visitor posts the register form. The user is stored with a bcrypt hash, logged in, and redirected home. A duplicate email gives the validation error.
2. **Login and logout:** a correct login changes the session id and redirects to the intended URL; a wrong password redirects back with "These credentials do not match our records." and the old email. Logout invalidates the session and gives a new CSRF token.
3. **Protected pages:** a guest who opens `/users` is redirected to `/login` (a JSON client gets 401); after login the app returns to `/users`. A logged-in user who opens `/login` goes home.
4. **Login throttling:** the sixth failed attempt in one minute is refused with the wait time; when the test clock moves past the minute, a login works again.
5. **Password change:** the user changes the password in one session; another session of the same user is logged out at its next request; the current session stays logged in.
6. **Authorization:** the author edits a post; another logged-in user gets 403 on the same edit page and does not see the edit link.
7. **API rate limit:** the 61st request in one minute to a throttled API route gets 429 with Retry-After and the X-RateLimit headers.
8. **Cache:** `remember` computes a value once and returns it until its lifetime ends (test clock); with the database store, two app instances on one SQLite file share the value.
9. **Feature test:** a test uses `actingAs(user)` to open a protected page and asserts the result.

## Open questions

1. **Libraries (research phase):** none expected; the cache, the rate limiter and the guard are our own code over the existing modules (hashing, encryption, session, database). Confirm in research.
2. **Typing the user (design phase):** how a handler gets a typed user (`request.user(as: User.self)`, or a generic auth package type) without a generic type name in the adapter.
3. **Cache serialization (design phase):** JSON for both stores; the database store needs a migration that the auth/cache package registers.
