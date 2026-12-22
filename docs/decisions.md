# Design decisions

Why setlog is built the way it is. Each point comes from the spec or a task design written before the code, not after.

## An append-only log of full snapshots, not tables with `updated_at`

The first client was meant to write offline and never learn whether its entries arrived: it resends until acknowledged, and the phone relays some of the same entries a second time. So "add a batch" has to mean "make sure these are recorded". With `event_id` as the primary key a repeat changes nothing and gets the same answer as the first time. A row with `updated_at` cannot tell a retried write from a new edit.

Every event carries the full state of one entity, not a diff. A conflict is then a comparison of two events, and a projection row is built without reading the previous state.

The log is the only copy. Projection tables are derived, updated in the same transaction as the append, and `rebuild-projections` throws them away and derives them again. Payloads are stored byte for byte, so a field this server build does not know survives a rebuild and still reaches the phone through Pull.

`server_seq` is a delivery cursor and nothing else. The server assigns it on acceptance under the write lock, so a number is never handed out twice or skipped, and a client asking "everything after 47" cannot silently miss an entry.

## Conflicts: later `occurred_at` wins, then the greater `event_id`

The rule is the same on every node and does not depend on arrival order. The server test applies the same events in every permutation and compares the resulting tables. The iPhone replica implements the rule in Swift and is checked against vectors generated from the Go code (`apple/WTCore/Tests/Vectors/`), so the two implementations cannot drift apart silently.

Where it loses data:

- **Whole-entity last write wins.** Two devices that edit different fields of the same entity while offline do not merge: the later snapshot replaces the other one, and its field edit is gone.
- **Device clocks.** `occurred_at` is the device clock. A device whose clock runs ahead wins against edits that happened later in real time. Accepted for one user with two devices.
- **Deletes and resurrections.** `DELETE` is a tombstone. An `UPSERT` with a later `occurred_at` brings the entity back, so a stale edit arriving after a delete can undo it.
- **No cascades.** Deleting a workout does not delete its sets; the client sends explicit `DELETE` events for the children. Orphans that slip through stay in the log and are hidden when read.
- **A resent `event_id` with different content** keeps the first copy. The second one is never projected, otherwise the tables would hold state the log does not.

## SQLite

One user, one server process. SQLite through `modernc.org/sqlite` needs no cgo, WAL lets Pull read while Push writes, and the single write lock is what makes `server_seq` safe: the append takes the lock before it reads the current maximum. `rebuild-projections` holds the same lock from its first read to its last write, so a Push that lands during a rebuild is not wiped. Backups are filesystem snapshots of the data directory, which keep the database and its WAL consistent together.

## A snapshot for the watch, not a replica

The watch app is on hold, but its code is in the repo. The watch only produces events and reads a compact snapshot: exercises, templates and the last sets per exercise. It never applies other devices' events or keeps history. The snapshot goes over WatchConnectivity as a file, with only its version in the application context, because the dictionary transports have practical size limits that a snapshot with history would exceed.

## Tailnet only, gRPC over TLS

The server listens only on its Tailscale address, with a certificate from `tailscale cert` and a static bearer token. There is no public endpoint. TLS is required anyway: iOS `URLSession` does not speak HTTP/2 without TLS. On iOS the client is connect-swift with its NIO transport, because the `URLSession` transport has no trailers and cannot carry gRPC.
