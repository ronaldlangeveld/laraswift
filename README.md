<div align="center">

# Laraswift

**Laravel's developer experience, written in Swift.**

A web framework for Swift 6 on top of [Hummingbird 2](https://github.com/hummingbird-project/hummingbird).
It follows the design of [Laravel for Go](https://github.com/laravel/go).

![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![Platforms](https://img.shields.io/badge/platforms-macOS%2014%2B%20%7C%20Linux-lightgrey)
![License: MIT](https://img.shields.io/badge/license-MIT-blue)
![Status: experiment](https://img.shields.io/badge/status-experiment-orange)

</div>

> [!WARNING]
> **Laraswift is an experiment.** It is not ready for production. The API changes without notice, and there is no release yet.
> Use it to learn, to try ideas, and to give feedback. Do not use it for an application that you must support.

---

## What is Laraswift?

Laraswift brings the concepts of Laravel to server-side Swift: routes, middleware, sessions, CSRF protection, validation, views, a query builder, models, migrations and console commands. The names are the Laravel names in Swift form (`router.get`, `Response.json`, `abort(.notFound)`, `session.flash`, `User.findOrFail`).

It is not a 1:1 copy of Laravel. When Swift has a better or simpler way, Laraswift uses the Swift way: `Codable` models, typed errors, structured concurrency and strict `Sendable` checks.

### Design rules

These rules come from Laravel for Go:

- **No global state.** There are no facades and no service container singletons. Two apps can run in one process, for example in parallel tests.
- **Explicit registration.** An app is a `Package` that registers its routes, middleware, services, views and commands.
- **Startup checks.** Boot collects every configuration, route, service and database problem, and reports all of them together before the app accepts a request.
- **Handlers return responses.** A handler is `(Request) async throws -> Response`.
- **Laravel wire compatibility.** Encrypted payloads, cookies and signed URLs use the same formats as Laravel, so they work with the same `APP_KEY`.

## A first look

```swift
import Laraswift

struct BlogApp: Package {
    let name = "blog"

    func register(_ registrar: Registrar) throws {
        registrar.routes { router in
            router.get("/") { _ in Response.view("home") }.name("home")
            router.get("/posts/{id}", PostController.show).name("posts.show")
            router.post("/posts", PostController.store).name("posts.store")
        }
        registrar.apiRoutes { router in
            router.get("/posts", PostApiController.index)
        }
    }
}

await run(Options(app: BlogApp(), packages: [DatabasePackage(migrations: BlogApp.migrations)]))
```

### Validation

```swift
struct NewPost: Validatable {
    var title: String
    var body: String
    var authorId: Int

    static var rules: [String: [Rule]] {
        [
            "title": [.required, .string, .max(255), .unique("posts", "title")],
            "body": [.required, .string],
            "author_id": [.required, .integer, .exists("users", "id")],
        ]
    }
}

@Sendable func store(_ request: Request) async throws -> Response {
    let input = try await request.validate(NewPost.self)   // a browser gets a redirect back; a JSON client gets 422
    let post = try await Post.create(request.db, Post(title: input.title, body: input.body, authorId: input.authorId))
    return Response.redirect(to: try request.urls.route("posts.show", ["id": "\(post.id!)"]))
        .with("status", "The post was published.")
}
```

### Models and the query builder

A model is a plain `Codable` struct. There is no macro and no hidden query.

```swift
struct Post: Timestamped {
    var id: Int?
    var title: String
    var body: String
    var authorId: Int
    var createdAt: Date?
    var updatedAt: Date?
}

let post = try await Post.findOrFail(request.db, 7)            // 404 when it does not exist

let (posts, page) = try await Post.query(request.db)
    .where("title", "like", "%swift%")
    .orderBy("created_at", .desc)
    .paginate(Post.self, perPage: 15, request: request)
return try Response.json(page.json(posts))                     // Laravel's pagination JSON

// Relations are loaded explicitly: one query for all authors.
let authors = try await Post.loadBelongsTo(User.self, foreignKey: "author_id", for: posts, request.db)
```

### Transactions

```swift
try await request.db.transaction { tx in
    try await tx.table("accounts").where("id", from).decrement("balance", by: amount)
    try await tx.table("accounts").where("id", to).increment("balance", by: amount)
    await tx.afterCommit { await notify(from, to) }            // runs only after the commit
}
```

Inside a transaction, every database call of the same connection joins the transaction, also `request.db`. A nested call uses a savepoint.

### Migrations

```swift
struct CreatePostsTable: Migration {
    var name: String { "2026_12_13_000001_create_posts_table" }

    func up(_ schema: Schema) async throws {
        try await schema.create("posts") { table in
            table.id()
            table.string("title").unique()
            table.text("body")
            table.foreignId("author_id").constrained("users").onDelete(.cascade)
            table.timestamps()
        }
    }
}
```

Migrations only go forward. Each one runs in its own transaction, under a lock, so two processes never run the same migration.

### Feature tests

```swift
@Test func aVisitorCanPublishAPost() async throws {
    let options = Options(app: BlogApp(), packages: [DatabasePackage(migrations: BlogApp.migrations)])
    let test = try await TestApp.boot(options, environment: [:], override: { _ in })
    defer { Task { await test.shutdown() } }

    try await test.post("/posts", form: ["title": "Hello", "body": "First post", "author_id": "1"])
        .assertRedirect(to: "/posts/1")
    try await test.assertDatabaseHas("posts", ["title": "Hello"])
}
```

Each `TestApp` gets its own SQLite database in memory, with the migrations already run.

## Features

| Area | What you get |
|---|---|
| **HTTP** | A router with named routes, groups, parameter patterns and method spoofing; typed requests and responses; JSON, HTML, redirects and `abort` |
| **Middleware** | Web and API groups, CORS, trusted proxies and hosts, security headers, trimmed input |
| **Sessions and cookies** | Encrypted cookies, sessions with flash data, CSRF protection that checks `Sec-Fetch-Site` |
| **Security** | AES-256-CBC and GCM encryption, bcrypt hashing, signed URLs, all compatible with Laravel |
| **Validation** | About 25 Laravel rules, async rules such as `unique` and `exists`, a redirect back with old input or a 422 JSON response |
| **Views** | [LeafKit](https://github.com/vapor/leaf-kit) templates with layouts, escaping, and the `route`, `url`, `csrf_field`, `old` and `errors` helpers |
| **Errors** | One error handler for HTML and JSON; error views; details are hidden when debug is off |
| **Database** | Postgres ([PostgresNIO](https://github.com/vapor/postgres-nio)) and SQLite ([SQLiteNIO](https://github.com/vapor/sqlite-nio)); raw SQL, transactions with savepoints, and `afterCommit` |
| **Query builder** | Immutable, with where clauses, joins, aggregates, writes, upsert and pagination with Laravel's JSON shape |
| **Models** | `Codable` structs with `find`, `findOrFail`, `save`, timestamps, and explicit `hasMany` and `belongsTo` loading |
| **Schema and migrations** | A portable schema builder and forward-only migrations with a lock |
| **Console** | `serve`, `route:list`, `key:generate`, `migrate`, `migrate:status`, `migrate:fresh`, and your own commands with Laravel-style signatures |
| **Testing** | `TestApp` with a cookie jar, a test clock, service fakes, chainable asserts and database asserts |
| **Packages** | The app and plug-in packages use the same `Registrar` hooks |

## Try the example app

The repository has an example app in [`Examples/app`](Examples/app). It has a users area with a form, a JSON API, posts, signed URLs, error pages and console commands.

You need Swift 6.2 or later, on macOS 14 or later, or on Linux.

```bash
git clone https://github.com/ronaldlangeveld/laraswift.git
cd laraswift

swift run example key:generate                       # writes a new APP_KEY into .env
echo "DATABASE_URL=sqlite:example.sqlite" >> .env

swift run example migrate
swift run example serve        # http://127.0.0.1:8000/users
```

To use Postgres, set `DATABASE_URL=postgres://user:password@127.0.0.1:5432/laraswift` in `.env`.

### Run the tests

```bash
swift test
```

The normal test run uses SQLite and needs no other software. To also run the Postgres tests, start a Postgres server and set `DATABASE_TEST_URL`:

```bash
docker run -d --rm --name laraswift-pg -e POSTGRES_PASSWORD=secret -e POSTGRES_DB=laraswift -p 55432:5432 postgres:17
DATABASE_TEST_URL=postgres://postgres:secret@127.0.0.1:55432/laraswift swift test
```

## Project structure

Laraswift is one Swift package with one library target for each area. An app imports the `Laraswift` umbrella module and adds the database modules when it needs them.

```
Sources/
  support    env, clock, encryption, hashing, sql
  core       config, http, console, session, routing, urls, validation, views, leaf-views,
             database, sqlite-driver, postgres-driver, query, models, schema, migrations
  http       middleware, web-middleware, error-handling
  kernel     kernel (boot, server, commands), database-package, test-harness, laraswift
Examples/app the example app
Tests/       one test target for each module, and the end-to-end flows
```

## How it is built

Laraswift is also an experiment in how software is built. It uses an **architecture-first** workflow:

1. The requirements, the research and every design decision are written down first, in [`.architect/`](.architect).
2. The public contract of each module (its types, functions and expected behaviors) is specified and approved in [`.architect/blueprint.json`](.architect/blueprint.json) before any code is written.
3. The module skeletons and test stubs are generated from the contracts.
4. Each module is then implemented from its contract alone, and each behavior in the contract becomes a test.
5. End-to-end flow tests boot the real example app, and an independent review checks each iteration.

The code is written by AI agents (Claude). A person approves the scope, the design and the contracts. Read [`.architect/ARCHITECTURE.md`](.architect/ARCHITECTURE.md) for the full design and [`.architect/decisions.md`](.architect/decisions.md) for the reasons behind it.

## Status and roadmap

| Iteration | Scope | Status |
|---|---|---|
| 1 | Core HTTP app: routing, middleware, sessions, CSRF, validation, views, errors, console, testing | Done |
| 2a | Database: drivers, query builder, models, migrations, pagination | Done; review fixes in progress |
| 2b | Auth: cache, rate limiting, session guard, abilities, login and register | Next |
| 3 | Background work: queues, events, the scheduler, Redis | Planned |
| 4 | Frontend and messages: Vite, mail, notifications, the HTTP client | Planned |
| — | Inertia as a plug-in package | Planned |

## Acknowledgements

- [Laravel](https://laravel.com) and [Laravel for Go](https://github.com/laravel/go), for the concepts and the design.
- [Hummingbird](https://github.com/hummingbird-project/hummingbird), the HTTP server below Laraswift.
- [Vapor](https://github.com/vapor) for LeafKit, PostgresNIO and SQLiteNIO.
- The [Swift Server Workgroup](https://www.swift.org/sswg/) libraries: swift-nio, swift-log, swift-crypto and swift-service-lifecycle.

Laraswift is not affiliated with or endorsed by Laravel.

## License

Laraswift is open-source software under the [MIT License](LICENSE).
