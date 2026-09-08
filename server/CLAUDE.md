# setlog

Go 1.25.0 · Kratos v3 · module `github.com/kdimtricp/setlog/server`

## Commands

    build: make build      test: make test       lint: make lint
    verify: make verify    run: make run

## Skills

- `go-kratos` — read before writing any Kratos call. Verified v3 signatures, CLI, v2→v3.
- `go-fintech` — money, ledgers, idempotency, balances, reconciliation.
- `go-project-init` — re-run to refresh this harness.

## Rules

- `rules/codestyle.md` — Go style and testing discipline.
- `rules/migrations.md` — goose discipline on tables with live traffic.

## Invariants

- `biz` declares repository interfaces; `data` implements them. `biz` never imports `data`.
- Transport types never leak above `internal/service`.
- A helper over a third-party type (`money.Amount`, `pgtype.UUID`) that a **second**
  layer needs becomes its own inert package under `internal/common/`, named for what it
  wraps — `internal/common/moneyx`, not one copy per layer. `internal/common` is a
  directory, never a package: nothing lives directly in it.
- Config is plain Go structs in `internal/conf`, read from the environment.
- No wire. Dependencies are wired by hand in `cmd/*/main.go`.
- Anything with `Start(ctx) error` / `Stop(ctx) error` goes into `kratos.Server(...)` —
  workers and consumers included.
- Build one vertical slice at a time — one feature end to end, not every repository first.
  Design top-down, implement bottom-up:
  - design order `model → api → service → biz → data` — each section places a demand on
    the one below it, so the repo methods are the ones biz actually needs and no others.
  - build order `model → data → biz → service → api` — each step compiles and is tested
    against the real thing beneath it instead of a fake that later turns out wrong, and
    the riskiest layer is finished first.
- The task is not done until `make verify` passes.
