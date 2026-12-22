-- +goose Up
CREATE TABLE device_sync_counters (
    device_id  TEXT    NOT NULL PRIMARY KEY,
    pushes     INTEGER NOT NULL,
    pulls      INTEGER NOT NULL,
    accepted   INTEGER NOT NULL,
    duplicates INTEGER NOT NULL,
    pushed_at  INTEGER
) STRICT;

CREATE TABLE device_rejections (
    device_id TEXT    NOT NULL,
    reason    TEXT    NOT NULL,
    events    INTEGER NOT NULL,
    PRIMARY KEY (device_id, reason)
) STRICT;

-- +goose Down
DROP TABLE device_rejections;
DROP TABLE device_sync_counters;
