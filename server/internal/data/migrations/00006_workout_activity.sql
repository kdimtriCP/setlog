-- +goose Up
ALTER TABLE workouts ADD COLUMN activity INTEGER NOT NULL DEFAULT 0;
ALTER TABLE workouts ADD COLUMN distance_m REAL NOT NULL DEFAULT 0;
ALTER TABLE workouts ADD COLUMN source TEXT NOT NULL DEFAULT '';

-- +goose Down
ALTER TABLE workouts DROP COLUMN source;
ALTER TABLE workouts DROP COLUMN distance_m;
ALTER TABLE workouts DROP COLUMN activity;
