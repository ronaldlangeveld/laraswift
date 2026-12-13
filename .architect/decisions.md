# Decision log

Append-only. Every change to an approved contract gets an entry. Newest last.

<!--
## D-001 · YYYY-MM-DD · <short title>
Modules: <ids>
Context: why the change was needed (e.g. discovered during implementation of X)
Decision: what changed in the blueprint
Consequences: affected modules / tests to revisit
-->

## D-001 · 2026-12-13 · Swift language adapter for af
Modules: (all)
Context: af has no Swift adapter. Laraswift is a Swift package, so af could not init, scaffold or verify it.
Decision: a project adapter in `.architect/languages/swift/adapter.ts`, agreed with the user:
- One SwiftPM target for each module (PascalCase name, kebab-case folder `Sources/<id>`). Test target `<X>Tests` in `Tests/<id>`.
- `Contract.swift` (generated): types, errors, `<X>Event`, `public protocol <X>API: Sendable`, `<X>Dependencies`.
- `Implementation.swift` (yours): `make<X>(_ deps:) -> any <X>API` and `Live<X>`, or public library functions.
- `Fakes.swift` (generated) in the test target: `Fake<X>` with `on<Member>` closures and `fake<X>Dependencies()`. Other test targets import `<X>Tests`. Swift has no Pick, so `uses` is enforced by the fakes at test time.
- Swift Testing. A pending test has the trait `.disabled("todo")`. Flow tests are in `Tests/flows/FlowTests.swift`.
- `Package.swift` is generated from the blueprint (targets, test targets, packages from `blueprint.libraries`, product mapping in `config.options.swift`). To own it, change its first line.
- Typecheck: `swift build --build-tests`. Tests: `swift test`.
Consequences: proven on a sample blueprint (port, implementation, library, service with `uses`, composition root, flow): scaffold builds, `af verify --run` passes. Swift imports whole modules, so af cannot detect a call to another module's factory from an import. Only the composition root may call factories; review checks this.

## D-002 · 2026-12-13 · LeafKit is the view engine
Modules: views (to be designed)
Context: iteration 1 needs plain HTML views before Inertia. The candidates were swift-mustache, Elementary, LeafKit, Stencil and an own Blade-like engine.
Decision: the user chose LeafKit (`vapor/leaf-kit`) from the start. It has real template files, layouts (`#extend`, `#export`, `#import`) and custom tags for the helpers. It stays behind a `ViewEngine` port, so another engine can be a plug-in package. If LeafKit needs a change, we send a pull request upstream.
Consequences: the research phase records LeafKit's evidence and checks escaping, custom tags, the `LeafData` conversion and use without Vapor. Inertia is a separate plug-in package (see requirements.md).

## D-003 · 2026-12-13 · Library policy and iteration 1 libraries
Modules: (all)
Context: the research phase for iteration 1 (see research.md). hummingbird-auth and LeafKit have fewer than 500 stars.
Decision: the user removed the star minimum. A library must instead have a commit on its default branch within the last 3 months, and a permissive license. Approved: Hummingbird 2, swift-service-lifecycle, swift-log, swift-crypto (Crypto, CryptoExtras), hummingbird-auth (HummingbirdBcrypt only, with a `$2y$` prefix wrapper) and LeafKit (behind a ViewEngine port). We build the `.env` reader and the console argument parser.
Rejected: CryptoSwift (pure Swift, license not declared on deps.dev), swift-configuration (no `${VAR}` interpolation, no error collection), swift-argument-parser (static command types do not fit a run-time registry), swift-mustache (the user chose LeafKit, D-002).
Consequences: `af libs check` cannot see commit dates for Swift repositories. Re-check the 3-month rule with the GitHub API when you run `af libs audit`.

## D-004 · 2026-12-13 · Iteration 1 module map and Swift API shape
Modules: all iteration 1 modules
Context: the design phase. Laraswift is a framework: its objects are built at boot from Options and Config, so af's static composition root does not fit.
Decision (approved by the user):
- 18 library modules in the layers support, core, http and kernel. The kernel is the run-time composition. The clock, the session store and the view engine are Swift protocols that apps and packages can implement. The kernel does not depend on leaf-views; an umbrella `Laraswift` target sets LeafKit as the default view engine.
- Handlers receive an explicit `Request`; the app is reached through `request.app` (no task-local or global state).
- The Swift adapter is extended: an API entry `Type.member` is a method (or `static` function) on a concrete type, with a compile-time check in the contract, and a type can be `opaque` (defined in Implementation.swift).
- Target names have the prefix `Laraswift` (LaraswiftHttp, LaraswiftConfig, ...), as Hummingbird does.
- swift-nio is a direct library for NIOThreadPool in the hashing module (last commit 2026-12-11, latest release 2.106.0).
Consequences: the adapter changes before the specify phase.

## D-005 · 2026-12-13 · Swift adapter: members of types and opaque types
Modules: (adapter)
Context: D-004. The af core requires each api name to be a unique identifier, so "Session.put" cannot be a name.
Decision: the receiver goes into the signature, and the name stays a unique identifier: `"name": "put", "signature": "Session.put(_ key: String, value: String)"`. Also `static Type.member(…)`, `mutating Type.member(…)`, `Type.init(…)`, `var Type.member: T` and `static var Type.member: T`. Only library modules may use these forms. A type definition `opaque struct|final class|class|actor|enum[: conformances]` is defined in Implementation.swift; the scaffold writes its skeleton once. The contract checks each member with a typed function reference or key path. Generic, mutating, consuming, inout, `some` and actor members are listed in the contract but not checked. The target prefix comes from `config.options.swift.targetPrefix`.
Consequences: tested on a sample: the scaffold builds, `af verify --run` passes, and a wrong argument label or a non-public type fails the build.

## D-006 · 2026-12-13 · Core layer contracts
Modules: config, http, session, validation, views, leaf-views, routing, urls (and the adapter)
Context: the specify phase for the core layer.
Decision:
- `apple/swift-http-types` 1.8.0 is a direct library (last commit 2026-12-10). LaraswiftHttp re-exports HTTPTypes (adapter option `reexports`). Reason: Hummingbird also defines `Request`, `Response` and `HTTPError`; modules that import Hummingbird only for the HTTP types would get name clashes. Only the kernel and the test harness import Hummingbird.
- `Request` and `Response` are value types. Middleware changes a copy and passes it to `next`. Typed attributes carry the session and other middleware state. `onFinish` callbacks are shared by all copies of a request.
- `JSONValue` is the one value type for input, session data, flash data and view data.
- Views render late: `Response.view(name, data)` attaches a `ViewPayload`, and the `ViewRenderer` middleware renders it. Reasons: tests can assert the view name and data; error pages use the same path; a later Inertia package can attach its own payload in the same way.
- Session stores use a token: the id for the memory store, the encrypted record for the cookie store. The stores need no HTTP types.
- Validation rules use field paths ("email", "items.*.name"), not KeyPaths. Reason: Laravel rules check the raw input before decoding (required, confirmed, nullable). This changes requirements.md item 7.
- Added dependencies: session → http (JSONValue, Request.session); views → session (view context); leaf-views → http; urls → http.
- Adapter additions: settable properties (`var T.x: V { get set }`), free functions with the name in the signature (overloads such as `abort`), `@escaping` closure fields in structs, and variadic parameters listed but not checked.
Consequences: the support and core scaffolds build, and `af verify --run` passes in a scratch copy.

## D-007 · 2026-12-13 · http and kernel layer contracts, umbrella module, flows
Modules: middleware, web-middleware, error-handling, console, kernel, test-harness, laraswift (new), leaf-views, views
Decision:
- A new module `laraswift` (kernel layer) is the umbrella target `Laraswift`. It re-exports all framework modules, so an app needs only `import Laraswift`, and its `run(_:)` sets LeafKit as the default view engine. The test harness is a second product, `LaraswiftTestHarness`.
- An app is a `Package` too: `Options(app: MyApp(), packages: [...])`. Packages and the app use the same `Registrar` hooks; package hooks run first. Requirement 11 needs this.
- `HandleErrors` renders error views itself (errors.<status>, errors.4xx/5xx, then a built-in page), so error pages work outside the view middleware and never fail.
- The CSRF check accepts `Sec-Fetch-Site: same-origin` first, then the token (as Laravel for Go does). The cookie format is Laravel's v2 prefix, so Laravel can read our cookies.
- `key:generate` runs before boot, so it works without APP_KEY.
- Test asserts throw `TestFailure` (tests are throwing tests), so the harness does not link the Testing module into a library target.
- leaf-views takes several template folders (app first, then package folders).
- Adapter: `internalProducts` keeps Hummingbird and other implementation libraries out of the generated files. Reason: Hummingbird's `Router`, `Request` and `Response` clash with ours.
- web-middleware depends on clock (session expiry).
Consequences: all 19 modules and 9 flows scaffold, build and pass `af verify --run` in a scratch copy (270 stubs, 405 test todos).

## D-008 · 2026-12-13 · Example app targets
Modules: (package layout)
Decision: the example app (requirements.md item 12) is not a framework module. It lives in Examples/app as a library target `ExampleApp` (the app Package and its views as SwiftPM resources) and an executable target `example`. The FlowTests target depends on ExampleApp (adapter option `flowDependencies`); it already depends on every module, LaraswiftTestHarness included.

## D-009 · 2026-12-13 · Laravel parity is a guide, not a rule
Modules: all
Context: the user said that Laraswift does not have to be an exact 1:1 copy of Laravel.
Decision: follow Laravel's concepts, names and developer experience, but prefer the Swift way when it is better or simpler. Do not add work only to match a PHP detail (for example PHP's password_needs_rehash result for $2a$ hashes). The wire compatibility that is already built (encrypted payloads, cookies, signed URLs) stays.

## D-010 · 2026-12-13 · Reopen test-harness
Modules: test-harness
Context: The harness makes a new APP_KEY for each test app. Without a dependency on encryption it needs its own random-number code, which af verify flags as a side effect. Add dependsOn encryption and use EncryptionKey.generate().
Decision: contract reopened for change (af reopen); details follow when it is approved again

## D-010 · 2026-12-13 · Fixes at the end of iteration 1
Modules: kernel, test-harness, leaf-views
- kernel: when Env or Config fails, boot still runs the registrations and the route checks, so one BootError reports all problems (the contract says so). Only the service step and later steps need Env and Config. The boot flow test found this bug.
- test-harness: reopened to add dependsOn encryption. The harness makes a new APP_KEY for each test app with EncryptionKey.generate(), and needs no random-number code of its own.
- test-harness: the harness adds a small private SessionProbe middleware to the web group, so the session asserts can read the session from the store. route:list of a TestApp shows it.
- leaf-views: allowSideEffects is true, because reading template files is the job of this module.

## D-011 · 2026-12-13 · Iteration 2 shape
Modules: (iteration 2)
Decision (user, 2026-12-13): iteration 2 is split into 2a (database) and 2b (auth). Models are Codable structs with a small Model protocol and string column names; no @Model macro now (a macro and KeyPath queries can come later). The drivers are Postgres and SQLite; MySQL stays in "Later". Password reset, email verification and the remember-me cookie stay out of iteration 2.

## D-012 · 2026-12-13 · Database libraries
Modules: (iteration 2a)
Decision: depend on vapor/postgres-nio 1.33.3 and vapor/sqlite-nio 1.13.3 only. Reject sql-kit and sqlite-kit (last commit older than 3 months), postgres-kit (needs sql-kit and the deprecated async-kit) and GRDB (SQLite only, system libsqlite3 on Linux). We build the SQL layer ourselves: placeholders, row decoding, savepoints, locks, URL parsing, the query builder and the schema builder. Evidence: research.md, iteration 2a section.

## D-013 · 2026-12-13 · Iteration 2a module map
Modules: sql, database, postgres-driver, sqlite-driver, query, models, schema, migrations, database-validation, database-package, validation, kernel, test-harness
Decision (user, 2026-12-13): 10 new modules. `sql` (support) holds the values, the dialects and row decoding without I/O. `database` defines the `DatabaseDriver` protocol; `postgres-driver` and `sqlite-driver` implement it, so the query builder and models never see the driver libraries. The database is an opt-in `DatabasePackage` in `Options.packages`; the kernel has no database code. Approved contract changes to finished modules (each through af reopen in the specify phase): validation gets async rules; kernel gets a Registrar hook for background services (the Postgres pool's run()); test-harness uses SQLite in memory by default and adds assertDatabaseHas and assertDatabaseMissing.
Rejected: a database built into the kernel (the kernel would depend on both drivers); a separate database-testing module.

## D-014 · 2026-12-13 · Reopen validation
Modules: validation
Context: Async rules: unique and exists (database-validation) query the database, so validate and Request.validate become async and Rule.check gets the app services (D-013).
Decision: contract reopened for change (af reopen); details follow when it is approved again

## D-015 · 2026-12-13 · Reopen kernel
Modules: kernel
Context: Registrar.background and App.shutdown: the Postgres pool must run while the app is alive, also during commands and checks (D-013).
Decision: contract reopened for change (af reopen); details follow when it is approved again

## D-016 · 2026-12-13 · Reopen test-harness
Modules: test-harness
Context: SQLite in memory by default, TestApp.db and the database asserts for the database feature tests (D-013).
Decision: contract reopened for change (af reopen); details follow when it is approved again

## D-017 · 2026-12-13 · Reopen database-package
Modules: database-package
Context: Contract change request from implementation: Database.init needs any WallClock (clock) and PostgresDriver.init needs a Logger (swift-log). Add clock to dependsOn and swift-log to packages. The API does not change.
Decision: contract reopened for change (af reopen); details follow when it is approved again

## D-014 · 2026-12-13 · End of iteration 2a
Modules: schema, (example app)
- schema: CREATE TABLE writes the foreign keys after all columns. SQLite rejects a column after a table constraint, so a column after foreignId().constrained() failed. The crud and validation flows found this bug. The fix is in the implementation; the contract does not change.
- Example app: the ExampleApp target depends on the database modules directly (blueprint config extraTargets). The Laraswift umbrella does not re-export them, so an app without a database does not build the drivers.
- Known limits for later: Query.having always quotes the name, so a select alias in HAVING works on SQLite only (needs a havingRaw contract change); a boot against an unreachable Postgres returns after about 10 seconds (the check times out after 5 seconds, and the pool shutdown waits for the PostgresNIO connect timeout); SQLite execute runs 2 extra queries to count changed rows.

## D-018 · 2026-12-13 · Reopen sql
Modules: sql
Context: Review round 1 of iteration 2a (REVIEW.md, R-001 to R-021): behaviors and members for the confirmed fixes.
Decision: contract reopened for change (af reopen); details follow when it is approved again

## D-019 · 2026-12-13 · Reopen database
Modules: database
Context: Review round 1 of iteration 2a (REVIEW.md, R-001 to R-021): behaviors and members for the confirmed fixes.
Decision: contract reopened for change (af reopen); details follow when it is approved again

## D-020 · 2026-12-13 · Reopen postgres-driver
Modules: postgres-driver
Context: Review round 1 of iteration 2a (REVIEW.md, R-001 to R-021): behaviors and members for the confirmed fixes.
Decision: contract reopened for change (af reopen); details follow when it is approved again

## D-021 · 2026-12-13 · Reopen query
Modules: query
Context: Review round 1 of iteration 2a (REVIEW.md, R-001 to R-021): behaviors and members for the confirmed fixes.
Decision: contract reopened for change (af reopen); details follow when it is approved again

## D-022 · 2026-12-13 · Reopen models
Modules: models
Context: Review round 1 of iteration 2a (REVIEW.md, R-001 to R-021): behaviors and members for the confirmed fixes.
Decision: contract reopened for change (af reopen); details follow when it is approved again

## D-023 · 2026-12-13 · Reopen migrations
Modules: migrations
Context: Review round 1 of iteration 2a (REVIEW.md, R-001 to R-021): behaviors and members for the confirmed fixes.
Decision: contract reopened for change (af reopen); details follow when it is approved again

## D-024 · 2026-12-13 · Reopen kernel
Modules: kernel
Context: Review round 1 of iteration 2a (REVIEW.md, R-001 to R-021): behaviors and members for the confirmed fixes.
Decision: contract reopened for change (af reopen); details follow when it is approved again

## D-025 · 2026-12-13 · Reopen database-package
Modules: database-package
Context: Review round 1 of iteration 2a (REVIEW.md, R-001 to R-021): behaviors and members for the confirmed fixes.
Decision: contract reopened for change (af reopen); details follow when it is approved again

## D-026 · 2026-12-13 · Reopen schema
Modules: schema
Context: Review round 1 of iteration 2a (REVIEW.md, R-001 to R-021): behaviors and members for the confirmed fixes.
Decision: contract reopened for change (af reopen); details follow when it is approved again

## D-015 · 2026-12-13 · Iteration 2b shape
Modules: (iteration 2b)
Decision (user, 2026-12-13): authorization uses typed ability functions (no gates or policies); 2b has the session guard only, with a Guard protocol for app-made guards (API tokens later); the cache has a memory store and a database store (redis in iteration 3); a session fingerprint (HMAC of the password hash) logs out other sessions after a password change.

## D-027 · 2026-12-13 · Reopen database
Modules: database
Context: Review round 2 of iteration 2a (R-022 to R-026).
Decision: contract reopened for change (af reopen); details follow when it is approved again

## D-028 · 2026-12-13 · Reopen postgres-driver
Modules: postgres-driver
Context: Review round 2 of iteration 2a (R-022 to R-026).
Decision: contract reopened for change (af reopen); details follow when it is approved again

## D-029 · 2026-12-13 · Reopen database-validation
Modules: database-validation
Context: Review round 2 of iteration 2a (R-022 to R-026).
Decision: contract reopened for change (af reopen); details follow when it is approved again

## D-016 · 2026-12-14 · Review round 2 of iteration 2a
Modules: database, postgres-driver, database-validation
Decision: an Opus check of the round 1 fixes found R-022 to R-026; all are fixed. The transaction scope counts its running statements and waits for them before COMMIT or ROLLBACK. A concurrent nested transaction throws and never waits. Also, a statement at one savepoint level throws "Concurrent use of one transaction by child tasks is not supported." while a nested transaction of that level is open (an addition of the fixer, in line with the database invariant). Postgres timestamps decode from the 1970 epoch, exact to the microsecond. Validation binds JSON numbers as text. Raw Postgres SQL needs ?::text where the server cannot infer the type.
