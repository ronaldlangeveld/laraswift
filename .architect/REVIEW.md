# Review report

Round 1 · changes since b81f599 (merge base b81f599c), including uncommitted · 85 file(s) · 2026-12-13
Open: 0 (0 confirmed, 0 unverified) · resolved 26 · won't fix 0 · rejected as false positives 0

## Resolved

- **R-001 · critical · correctness** `Sources/query/Implementation.swift:335` delete() and update() ignore limit, offset, orderBy and joins
  - Resolved: traced: delete() at Sources/query/Implementation.swift:335 uses only whereClause(); proof test on SQLite deletes 5 of 5 rows

- **R-004 · critical · correctness** `Sources/database/Implementation.swift:81` A cancelled task leaves the SQLite connection in an open transaction
  - Resolved: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-002 · high · correctness** `Sources/postgres-driver/PostgresMapping.swift:57` Postgres: a string binding on an integer column fails (exists/unique on form input give 500)
  - Resolved: PostgresMapping.swift:57 binds .string with bindings.append(text) (type text); proof test on Postgres 17 gives 'operator does not exist: bigint = text'

- **R-005 · high · correctness** `Sources/database/Implementation.swift:151` An unstructured Task made in a transaction body writes into a later transaction of another caller
  - Resolved: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-006 · high · correctness** `Sources/database/Implementation.swift:151` afterCommit from a Task that ends after the transaction is lost
  - Resolved: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-007 · high · correctness** `Sources/postgres-driver/PostgresMapping.swift:61` A Date loses 1 microsecond on Postgres in about 17% of values
  - Resolved: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-008 · high · security** `Sources/postgres-driver/PostgresMapping.swift:63` A NaN Decimal binding stops the process
  - Resolved: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-015 · high · correctness** `Examples/app/Sources/ExampleApp/UserController.swift:26` An email longer than 255 characters gives 500 on Postgres, not 422
  - Resolved: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-022 · high · correctness** `Sources/database/Implementation.swift:74` R-005 still open: a late task can write into another caller's transaction
  - Resolved: read Implementation.swift:74 (defer scope.close() after COMMIT); Opus stress test V1

- **R-023 · high · correctness** `Sources/database/Implementation.swift:120` A nested transaction that waits for a sibling nested transaction deadlocks (new, from the R-010 fix)
  - Resolved: Opus check: review-a concurrentSavepoints and V2 hang

- **R-024 · high · correctness** `Sources/postgres-driver/PostgresMapping.swift:174` R-007 still open: the Postgres date decode loses 1 microsecond
  - Resolved: read PostgresMapping.swift:174; Opus check V12 counts

- **R-003 · medium · performance** `Sources/models/Implementation.swift:94` loadHasMany/loadBelongsTo fail above 65535 keys on Postgres
  - Resolved: Postgres wire protocol limits a statement to 65535 parameters (Int16 count); proof test with 70,000 keys throws tooManyParameters

- **R-009 · medium · correctness** `Sources/sql/Implementation.swift:120` The ? scanner does not know comments, E'' escapes or dollar quotes
  - Resolved: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-010 · medium · correctness** `Sources/database/Implementation.swift:104` Nested transactions in child tasks corrupt the savepoints
  - Resolved: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-011 · medium · correctness** `Sources/sqlite-driver/SQLiteMapping.swift:17` The changed-row count is wrong for concurrent execute calls in one transaction
  - Resolved: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-012 · medium · correctness** `Sources/postgres-driver/PostgresURL.swift:30` An IPv6 host does not work
  - Resolved: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-013 · medium · correctness** `Sources/sql/SQLDateText.swift:46` Date text accepts days that do not exist
  - Resolved: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-016 · medium · correctness** `Sources/database-package/Implementation.swift:145` DB_MIGRATE=auto runs the migrations although the boot fails
  - Resolved: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-017 · medium · correctness** `Sources/kernel/Implementation.swift:169` An app that is not shut down keeps its pool open for the process
  - Resolved: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-018 · medium · tests** `Sources/migrations/Implementation.swift:40` migrate does not report the migrations that committed before a failure
  - Resolved: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-025 · medium · correctness** `Sources/database-validation/Implementation.swift:69` R-002 still open: unique or exists with a JSON number on a text column fails on Postgres
  - Resolved: Opus check: pgUniqueWithJSONNumber fails on Postgres 17

- **R-026 · medium · correctness** `Sources/postgres-driver/PostgresMapping.swift:108` Untyped string bindings break raw SQL where Postgres cannot infer the type (new, from the R-002 fix)
  - Resolved: Opus check V10 on Postgres 17

- **R-014 · low · maintainability** `Sources/sql/RowDecoder.swift:138` Enum decode errors lose the column or name the wrong cause
  - Resolved: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-019 · low · architecture** `Sources/database-package/Implementation.swift:58` The background task runs the DriverBox driver, not the driver of the Database service
  - Resolved: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-020 · low · correctness** `Sources/schema/SchemaSQL.swift:174` A Double default that is not finite gives invalid DDL
  - Resolved: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-021 · low · maintainability** `Examples/app/Sources/ExampleApp/Migrations.swift:28` Two comments describe the fixed foreign key order bug
  - Resolved: read SchemaSQL.swift: constraints are written after all columns
