# Migration rules

Migrations run at service startup, on top of live traffic. Everything here follows from that.

**Before any of that, the one that bites on day one: never edit a migration that has
already been applied.** goose records a version in `goose_db_version` once and never looks
at that file's contents again, so editing `00001_init.sql` after a single `make up` is a
silent no-op — the schema in the file and the schema in the database diverge with nothing
reporting it. Applies to the scaffolded `00001_init.sql` too: fill it in *before* the
first run, or leave it alone and add `make new-migration name=...`. The only safe way to
change an applied migration is `make migrate-down` first, and that only works locally
where losing the data is free.

- Create and drop indexes on live tables only with `CONCURRENTLY`, under
  `-- +goose NO TRANSACTION`. That annotation applies to the whole file including `Down`,
  so **every statement in the file must be idempotent** — an interrupted build leaves an
  INVALID index that `IF NOT EXISTS` will not rebuild.
- Backfill in batches with a `COMMIT` between them, iterating by an **ascending key**, never
  by a "not filled in yet" predicate. An expression that can yield NULL keeps a row under
  such a predicate forever.
- Change a column type by add / backfill / swap. Never `ALTER COLUMN ... TYPE` on a live
  table. Drop the old column in a separate, later migration.
- Add `NOT NULL` as `CHECK (...) NOT VALID` first, then `VALIDATE CONSTRAINT`.
- A statement that needs longer than the runner's `statement_timeout` raises it itself:
  `SET LOCAL` inside a transactional migration, a session `SET` plus an explicit restore
  in a `NO TRANSACTION` one.
- One migration, one concern. A file that both adds an index and backfills a column cannot
  be rerun after a partial failure.
