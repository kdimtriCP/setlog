-- +goose Up
CREATE TABLE template_item_sets (
    template_id  TEXT    NOT NULL,
    item_ord     INTEGER NOT NULL,
    ord          INTEGER NOT NULL,
    type         INTEGER NOT NULL,
    weight_kg    REAL    NOT NULL,
    reps         INTEGER NOT NULL,
    duration_sec INTEGER NOT NULL,
    distance_m   REAL    NOT NULL,
    PRIMARY KEY (template_id, item_ord, ord)
) STRICT;

-- +goose Down
DROP TABLE template_item_sets;
