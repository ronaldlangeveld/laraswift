// End-to-end flow tests, one for each blueprint flow. Build the real app
// (override only what must not leave the process) and drive it through its public API, as a user does.
// Keep these tests: they are the acceptance tests of every iteration.

import Testing

/// Flow: The app boots and reports all startup problems together
///
/// Modules: env, config, routing, kernel
///
/// 1. boot with a valid .env: routes, services and middleware groups are ready
/// 2. boot with a missing APP_KEY, an invalid SERVER_PORT and two routes with the same name
/// 3. one BootError lists all three problems
@Test("flow: The app boots and reports all startup problems together", .disabled("todo"))
func flowBoot() async throws {}

/// Flow: A browser gets an HTML page
///
/// Modules: kernel, middleware, web-middleware, session, routing, http
///
/// 1. GET / with cookies
/// 2. the global and web middleware run, the session starts
/// 3. the handler returns text
/// 4. the response has the security headers and an encrypted session cookie
@Test("flow: A browser gets an HTML page", .disabled("todo"))
func flowWebRequest() async throws {}

/// Flow: A form post fails validation, then passes
///
/// Modules: kernel, web-middleware, session, validation, error-handling, views, leaf-views, urls
///
/// 1. GET /users/create and read the CSRF token
/// 2. POST /users with an invalid email: redirect back with errors and old input
/// 3. GET /users/create shows the error and the old value
/// 4. POST /users with valid input: redirect to users.index with a flash status
/// 5. the next page shows the status once
@Test("flow: A form post fails validation, then passes", .disabled("todo"))
func flowFormValidation() async throws {}

/// Flow: A JSON client uses the API
///
/// Modules: kernel, routing, validation, error-handling, http
///
/// 1. POST /api/users with JSON and no CSRF token
/// 2. invalid input gives 422 JSON with errors
/// 3. valid input gives 201 JSON
/// 4. GET /api/users/{id} with a non-numeric id gives 404 JSON
@Test("flow: A JSON client uses the API", .disabled("todo"))
func flowApiRequest() async throws {}

/// Flow: Errors become safe responses
///
/// Modules: kernel, error-handling, views, http
///
/// 1. abort(403) on a web route renders errors/403
/// 2. a thrown error with debug off gives 500 Server Error and is logged
/// 3. the same error with debug on shows its description
/// 4. an unknown path gives 404 and a wrong method gives 405
@Test("flow: Errors become safe responses", .disabled("todo"))
func flowErrors() async throws {}

/// Flow: The app binary runs commands
///
/// Modules: kernel, console, encryption
///
/// 1. key:generate writes APP_KEY into .env without a booted app
/// 2. route:list prints the route table
/// 3. a registered app command runs with arguments and options
/// 4. an unknown command prints an error and returns 1
@Test("flow: The app binary runs commands", .disabled("todo"))
func flowConsoleCommand() async throws {}

/// Flow: A feature test drives the app in memory
///
/// Modules: test-harness, kernel, session, clock
///
/// 1. boot a TestApp with a fake service
/// 2. post a form and follow the redirect
/// 3. assert status, view, view data and session values
/// 4. move the TestClock and see the session expire
@Test("flow: A feature test drives the app in memory", .disabled("todo"))
func flowFeatureTest() async throws {}

/// Flow: An HTML page uses a layout, helpers and error views
///
/// Modules: views, leaf-views, urls, kernel, error-handling
///
/// 1. GET /users/create renders users.create with the layout
/// 2. the page has the CSRF field, old input and error messages
/// 3. a link uses route("users.index")
/// 4. GET /missing renders errors/404 with the layout
@Test("flow: An HTML page uses a layout, helpers and error views", .disabled("todo"))
func flowHtmlPage() async throws {}

/// Flow: A package extends the app with no core change
///
/// Modules: kernel, views, routing, console
///
/// 1. a package registers a route, a middleware in the web group, a view folder, a view helper, a service, a command, an error renderer and a check
/// 2. the app replaces the package middleware by type
/// 3. a request uses all package parts
/// 4. a failing package check stops the boot
@Test("flow: A package extends the app with no core change", .disabled("todo"))
func flowPackage() async throws {}
