-- +goose Up
CREATE TABLE exercises (
    id               TEXT    NOT NULL PRIMARY KEY,
    occurred_at      INTEGER NOT NULL,
    event_id         TEXT    NOT NULL,
    deleted          INTEGER NOT NULL DEFAULT 0,
    name             TEXT    NOT NULL DEFAULT '',
    kind             INTEGER NOT NULL DEFAULT 0,
    default_rest_sec INTEGER NOT NULL DEFAULT 0,
    weight_step_kg   REAL    NOT NULL DEFAULT 0,
    notes            TEXT    NOT NULL DEFAULT '',
    archived         INTEGER NOT NULL DEFAULT 0
) STRICT;

CREATE TABLE templates (
    id          TEXT    NOT NULL PRIMARY KEY,
    occurred_at INTEGER NOT NULL,
    event_id    TEXT    NOT NULL,
    deleted     INTEGER NOT NULL DEFAULT 0,
    name        TEXT    NOT NULL DEFAULT '',
    position    INTEGER NOT NULL DEFAULT 0,
    archived    INTEGER NOT NULL DEFAULT 0
) STRICT;

CREATE TABLE template_items (
    template_id    TEXT    NOT NULL,
    ord            INTEGER NOT NULL,
    exercise_id    TEXT    NOT NULL,
    position       INTEGER NOT NULL,
    target_sets    INTEGER NOT NULL,
    target_reps    INTEGER NOT NULL,
    rest_sec       INTEGER NOT NULL,
    superset_group INTEGER NOT NULL,
    notes          TEXT    NOT NULL,
    PRIMARY KEY (template_id, ord)
) STRICT;

CREATE TABLE workouts (
    id              TEXT    NOT NULL PRIMARY KEY,
    occurred_at     INTEGER NOT NULL,
    event_id        TEXT    NOT NULL,
    deleted         INTEGER NOT NULL DEFAULT 0,
    name            TEXT    NOT NULL DEFAULT '',
    template_id     TEXT    NOT NULL DEFAULT '',
    started_at      INTEGER,
    finished_at     INTEGER,
    notes           TEXT    NOT NULL DEFAULT '',
    hk_workout_uuid TEXT    NOT NULL DEFAULT ''
) STRICT;

CREATE TABLE workout_exercises (
    id             TEXT    NOT NULL PRIMARY KEY,
    occurred_at    INTEGER NOT NULL,
    event_id       TEXT    NOT NULL,
    deleted        INTEGER NOT NULL DEFAULT 0,
    workout_id     TEXT    NOT NULL DEFAULT '',
    exercise_id    TEXT    NOT NULL DEFAULT '',
    position       INTEGER NOT NULL DEFAULT 0,
    superset_group INTEGER NOT NULL DEFAULT 0,
    notes          TEXT    NOT NULL DEFAULT ''
) STRICT;

CREATE TABLE sets (
    id                  TEXT    NOT NULL PRIMARY KEY,
    occurred_at         INTEGER NOT NULL,
    event_id            TEXT    NOT NULL,
    deleted             INTEGER NOT NULL DEFAULT 0,
    workout_exercise_id TEXT    NOT NULL DEFAULT '',
    position            INTEGER NOT NULL DEFAULT 0,
    type                INTEGER NOT NULL DEFAULT 0,
    weight_kg           REAL    NOT NULL DEFAULT 0,
    reps                INTEGER NOT NULL DEFAULT 0,
    duration_sec        INTEGER NOT NULL DEFAULT 0,
    distance_m          REAL    NOT NULL DEFAULT 0,
    rpe                 REAL    NOT NULL DEFAULT 0,
    completed_at        INTEGER
) STRICT;

-- +goose Down
DROP TABLE sets;
DROP TABLE workout_exercises;
DROP TABLE workouts;
DROP TABLE template_items;
DROP TABLE templates;
DROP TABLE exercises;
