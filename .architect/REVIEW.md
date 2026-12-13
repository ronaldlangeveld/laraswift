# Review report

Round 1 · changes since b81f599 (merge base b81f599c), including uncommitted · 85 file(s) · 2026-12-13
Open: 21 (21 confirmed, 0 unverified) · resolved 0 · won't fix 0 · rejected as false positives 0

## Confirmed

- **R-001 · critical · correctness** `Sources/query/Implementation.swift:335` delete() and update() ignore limit, offset, orderBy and joins
  - Evidence: delete() and update() build SQL from whereClause() only. On SQLite, where(flag,1).orderBy(id).limit(1).delete() deleted 5 of 5 rows (review proof test deleteWithLimitDeletesOnlyOne); update with limit(1) changed 5 rows.
  - Fix: With limit, offset, orders or joins, write DELETE/UPDATE ... WHERE id IN (SELECT id FROM t ... ORDER BY ... LIMIT ?), also for increment and decrement; or throw DatabaseError for these clauses. Add contract tests.
  - Verified: traced: delete() at Sources/query/Implementation.swift:335 uses only whereClause(); proof test on SQLite deletes 5 of 5 rows

- **R-004 · critical · correctness** `Sources/database/Implementation.swift:81` A cancelled task leaves the SQLite connection in an open transaction
  - Evidence: SQLiteNIO runIfActive throws CancellationError in a cancelled task, so try? ROLLBACK does nothing; the next transaction fails with 'cannot start a transaction within a transaction' (proof test review-a 'cancel in the middle of a transaction'). COMMIT has the same problem.
  - Fix: Run COMMIT, ROLLBACK and ROLLBACK TO SAVEPOINT in a context that is not cancelled (for example an unstructured Task); let the SQLite driver roll back an open transaction (sqlite3_get_autocommit) before it releases the gate.
  - Verified: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-002 · high · correctness** `Sources/postgres-driver/PostgresMapping.swift:57` Postgres: a string binding on an integer column fails (exists/unique on form input give 500)
  - Evidence: Strings bind with the type text. validate({user_id: "1"}, exists(pgusers,id)) throws 'operator does not exist: bigint = text' on Postgres 17 (proof test pgExistsWithFormStringId); unique with a JSON number on a text column throws 'text = bigint'. Form input is always a string, so where("id", request.string("id")) fails too.
  - Fix: Bind .string with no type (OID 0, unknown) so that the server infers it, as PDO does; add a Postgres integration test for exists with a string id.
  - Verified: PostgresMapping.swift:57 binds .string with bindings.append(text) (type text); proof test on Postgres 17 gives 'operator does not exist: bigint = text'

- **R-005 · high · correctness** `Sources/database/Implementation.swift:151` An unstructured Task made in a transaction body writes into a later transaction of another caller
  - Evidence: Task {} copies the task-local scope; after the transaction ends it still uses scope.connection without the SQLite gate; its INSERT ran inside another caller's transaction and was rolled back with no error (proof test review-a).
  - Fix: Add an isOpen flag to TransactionScope, set to false after COMMIT or ROLLBACK; a closed scope throws (kind transaction) or leases a new connection.
  - Verified: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-006 · high · correctness** `Sources/database/Implementation.swift:151` afterCommit from a Task that ends after the transaction is lost
  - Evidence: The callback goes into a scope that already committed and never runs; inTransaction stays true (proof test review-a).
  - Fix: With the isOpen flag, run the callback at once when the scope is closed.
  - Verified: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-007 · high · correctness** `Sources/postgres-driver/PostgresMapping.swift:61` A Date loses 1 microsecond on Postgres in about 17% of values
  - Evidence: PostgresNIO truncates the fraction; 50 of 308 dates came back 1 us smaller (proof test review-a 'a Date keeps its microsecond'); this breaks the sql invariant, and SQLite rounds.
  - Fix: Round to whole microseconds since 2000-01-01 and bind through an own PostgresEncodable timestamptz.
  - Verified: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-008 · high · security** `Sources/postgres-driver/PostgresMapping.swift:63` A NaN Decimal binding stops the process
  - Evidence: Decimal(1)/Decimal(0) bound on Postgres traps in PostgresData+Numeric.swift:94 'Unexpectedly found nil' (review-a test1.log); user input can reach a Decimal binding.
  - Fix: Throw SQLError.encoding or DatabaseError(kind: .query) when decimal.isNaN.
  - Verified: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-015 · high · correctness** `Examples/app/Sources/ExampleApp/UserController.swift:26` An email longer than 255 characters gives 500 on Postgres, not 422
  - Evidence: No max(255) on the email rule; varchar(255) on Postgres rejects it; POST /api/users with a 262-character email gave 500 (proof test review-c).
  - Fix: Add .max(255) to the email rule in NewUser and users:create.
  - Verified: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-003 · medium · performance** `Sources/models/Implementation.swift:94` loadHasMany/loadBelongsTo fail above 65535 keys on Postgres
  - Evidence: whereIn binds one parameter per key; loadBelongsTo with 70,000 children throws tooManyParameters on Postgres (proof test pgLoadBelongsToManyKeys).
  - Fix: Chunk the keys in the loaders (for example 10,000 per query) and merge; document the bind limit on whereIn and insert(rows:).
  - Verified: Postgres wire protocol limits a statement to 65535 parameters (Int16 count); proof test with 70,000 keys throws tooManyParameters

- **R-009 · medium · correctness** `Sources/sql/Implementation.swift:120` The ? scanner does not know comments, E'' escapes or dollar quotes
  - Evidence: '-- don''t' and '/* it''s */' comments throw bindingCount; Postgres E'it\'s ?' compiles the ? inside the string; $$what?$$ throws (proof tests review-a).
  - Fix: Skip -- to the line end and /* */; on Postgres skip $tag$...$tag$ and treat backslash as an escape in E'' strings.
  - Verified: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-010 · medium · correctness** `Sources/database/Implementation.swift:104` Nested transactions in child tasks corrupt the savepoints
  - Evidence: Child task A gets sp1, B gets sp2; A's ROLLBACK TO sp1 removes sp2 and the outer transaction rolls back (proof test review-a). The limit is only a code comment.
  - Fix: Use unique savepoint names (a counter that only grows), or detect concurrent nested transactions and throw; state the limit in the contract.
  - Verified: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-011 · medium · correctness** `Sources/sqlite-driver/SQLiteMapping.swift:17` The changed-row count is wrong for concurrent execute calls in one transaction
  - Evidence: Two async let execute calls mix their 3-query sequences: 185 of 200 runs gave wrong counts (proof test review-a).
  - Fix: Serialize execute on the connection wrapper with a lock or an actor.
  - Verified: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-012 · medium · correctness** `Sources/postgres-driver/PostgresURL.swift:30` An IPv6 host does not work
  - Evidence: URLComponents.host keeps the brackets ([::1]); the connection to a live server on [::1] failed after 71 s (review-a).
  - Fix: Remove [ and ] around the host before the configuration.
  - Verified: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-013 · medium · correctness** `Sources/sql/SQLDateText.swift:46` Date text accepts days that do not exist
  - Evidence: parse("2023-02-30") gives 2023-03-02 and 2023-02-29 gives 2023-03-01 (proof tests review-a).
  - Fix: Check the day against the days of the month and leap years.
  - Verified: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-016 · medium · correctness** `Sources/database-package/Implementation.swift:145` DB_MIGRATE=auto runs the migrations although the boot fails
  - Evidence: Boot runs every check also with issues; a duplicate route name gave a BootError, but the SQLite file then had all tables (proof test review-c).
  - Fix: Run the auto-migrate only when no other boot issue exists (a post-check step, or pass the issues to the check).
  - Verified: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-017 · medium · correctness** `Sources/kernel/Implementation.swift:169` An app that is not shut down keeps its pool open for the process
  - Evidence: App stores itself in its services and the task closures capture it, so App is never freed; 3 TestApps without shutdown left 3 Postgres connections (proof test review-c). Flow tests call shutdown only on the last line.
  - Fix: Capture the App weakly in background closures and do not store it strongly in its services; shut down in a defer or a withTestApp helper in tests.
  - Verified: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-018 · medium · tests** `Sources/migrations/Implementation.swift:40` migrate does not report the migrations that committed before a failure
  - Evidence: On a failure the output is only the error, but the table has 3 new rows (proof test review-c); flowMigrate does not check this.
  - Fix: Carry the completed names in MigrationError and print 'Migrated: <name>' for each before the error.
  - Verified: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-014 · low · maintainability** `Sources/sql/RowDecoder.swift:138` Enum decode errors lose the column or name the wrong cause
  - Evidence: An unknown Int enum value gives decoding(column: ""); an unknown String enum value says 'invalid JSON' (review-a); also a year below 1 is written as text that parse cannot read.
  - Fix: Rethrow DecodingError with the column; use the JSON path only for text that starts with { or [; reject dates before year 1.
  - Verified: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-019 · low · architecture** `Sources/database-package/Implementation.swift:58` The background task runs the DriverBox driver, not the driver of the Database service
  - Evidence: A test that overrides Database must run its driver by hand (flowRelationships); a Postgres override would wait for ever.
  - Fix: Run the driver of the resolved Database service, or document the override pattern.
  - Verified: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-020 · low · correctness** `Sources/schema/SchemaSQL.swift:174` A Double default that is not finite gives invalid DDL
  - Evidence: defaultValue(Double.nan) writes DEFAULT nan (proof test review-c).
  - Fix: Throw SchemaError.unsupported for a value that is not finite.
  - Verified: failing proof test by the Opus review agent (review-a or review-c), log checked

- **R-021 · low · maintainability** `Examples/app/Sources/ExampleApp/Migrations.swift:28` Two comments describe the fixed foreign key order bug
  - Evidence: SchemaSQL now writes constraints after all columns, so the comments are wrong.
  - Fix: Remove the two comments.
  - Verified: read SchemaSQL.swift: constraints are written after all columns
