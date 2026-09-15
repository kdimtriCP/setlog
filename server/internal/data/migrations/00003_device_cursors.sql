-- +goose Up
CREATE TABLE device_cursors (
    device_id       TEXT    NOT NULL PRIMARY KEY,
    last_server_seq INTEGER NOT NULL,
    pulled_at       INTEGER NOT NULL
) STRICT;

-- +goose Down
DROP TABLE device_cursors;
