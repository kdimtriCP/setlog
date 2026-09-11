-- +goose Up
CREATE TABLE events (
    server_seq  INTEGER NOT NULL PRIMARY KEY,
    event_id    TEXT    NOT NULL UNIQUE,
    device_id   TEXT    NOT NULL,
    device_seq  INTEGER NOT NULL,
    occurred_at INTEGER NOT NULL,
    op          TEXT    NOT NULL,
    kind        TEXT    NOT NULL,
    entity_id   TEXT    NOT NULL,
    payload     BLOB
) STRICT;

CREATE INDEX events_by_entity ON events (entity_id, occurred_at, event_id);

-- +goose Down
DROP TABLE events;
