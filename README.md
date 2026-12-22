# setlog

A strength training log for one person who trains without a phone. Sets are logged on Apple Watch, the iPhone app edits the exercise catalog, templates and history, and a small Go server keeps the whole log. It replaces Strong for my own use; there is no multi-user mode and no public endpoint.

## How it works

Every change is an `Event`: a full snapshot of one entity (exercise, template, workout, workout exercise, set) with `UPSERT` or `DELETE`. The log is append-only and every node reads the same events.

```
watchOS ──events (WatchConnectivity)──▶ iOS ──Push/Pull (gRPC, TLS)──▶ Go server
        ◀──────── snapshot ────────────     ◀───────────────────────
```

- **Watch** logs a workout standalone. It writes events into a local outbox and reads a compact snapshot: exercises, templates and the last sets per exercise. It is not a replica.
- **iPhone** holds a full replica, relays watch events to the server without rewriting their authorship and builds the snapshot for the watch.
- **Server** stores the log in SQLite, assigns `server_seq` and builds projections. It is reachable only inside a Tailscale tailnet, with a `tailscale cert` certificate and a static bearer token.

Conflicts on one entity resolve by the larger `occurred_at`, then the larger `event_id`. The rule is the same on every node, and `rebuild-projections` gives the same state from the log alone. Deletes are tombstones; cascades are explicit `DELETE` events.

Why it is built this way, and where the conflict rule loses data: [docs/decisions.md](docs/decisions.md).

## Status

- Server: event store, projections, `SyncService` Push/Pull over gRPC with TLS, Strong CSV import, `verify`, `export-csv`, `merge-exercise`, sync counters on a localhost `/stats`. Deployed, with a disposable staging instance for client tests.
- Watch: local store, outbox, workout screens (start, workout, set entry, finish), survives an app restart. Rest timer and HealthKit wait for a device build.
- iPhone: full replica that applies events by the same conflict rule as the server (checked against vectors generated from the Go code), sync engine, exercises, templates, history and settings screens.
- Watch ↔ iPhone relay over WatchConnectivity is merged but not yet checked on devices: the simulator does not deliver `transferUserInfo` and `transferFile`.

## Layout

```
proto/setlog/v1/   the contract, buf module at the repo root
server/            Go module, Kratos v3: cmd/api, cmd/cli, internal/{biz,data,service,server}
apple/             setlog.xcodeproj: iOS target `setlog`, watchOS target `setlog Watch App`
apple/WTCore/      Swift package shared by both targets: generated proto, GRDB stores
```

`buf generate` runs on Linux and writes both the Go code and the Swift code. The generated Swift is committed, so building the Apple side needs neither buf nor Go.

## Server

Go 1.26, SQLite through `modernc.org/sqlite` (no cgo). From `server/`:

```sh
make verify     # build, golangci-lint, tests with -race, govulncheck
make run        # cmd/api with the config from the environment
```

Configuration is environment only: `SQLITE_PATH`, `AUTH_TOKEN`, `GRPC_ADDR`, `HTTP_ADDR`, `TLS_CERT_FILE`, `TLS_KEY_FILE`, plus the HTTP timeouts in `server/deploy/env.example`. gRPC listens on the tailnet address; HTTP is for local debugging and binds to localhost.

`cmd/cli` works on the same database:

```sh
cli migrate
cli import-strong export.csv --tz Europe/Belgrade --templates-from-history
cli verify                 # workouts, sets, exercises with inferred kind, last sets
cli export-csv > strong.csv # back to Strong's CSV format
cli merge-exercise <from-id> <into-id>
cli rebuild-projections
```

Re-importing the same Strong export is a no-op: ids are UUIDv5 from the file hash and the row. `server/deploy/` has the systemd user units and the runbook.

## Apple

Xcode on macOS, iOS and watchOS 26. `WTCore` is a local Swift package with swift-testing tests:

```sh
cd apple/WTCore && swift build && swift test
```

The apps are signed with a free Personal Team, so a build on a device lasts 7 days and is re-signed from Xcode. The bundle ids `com.kdimtri.setlog` and `com.kdimtri.setlog.watchkitapp` are fixed.
