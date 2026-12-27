package main

import (
	"bytes"
	"context"
	"database/sql"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/conf"
	"github.com/kdimtricp/setlog/server/internal/data"
)

const goldenCSV = "../../testdata/strong_workouts_2408-0709.csv"

const twoWorkoutsCSV = `Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,RPE
2026-09-01 10:00:00,push,1h 4m,Bench Press,W,40.0,10.0,0,0.0,
2026-09-01 10:00:00,push,1h 4m,Bench Press,1,80.0,5.0,0,0.0,8
2026-09-03 10:00:00,push,50m,Bench Press,1,82.5,5.0,0,0.0,
2026-09-03 10:00:00,push,50m,Dip,1,0,12.0,0,0.0,
`

func writeCSV(t *testing.T, content string) string {
	t.Helper()

	path := filepath.Join(t.TempDir(), "strong.csv")
	require.NoError(t, os.WriteFile(path, []byte(content), 0o600))

	return path
}

func openDB(t *testing.T, cfg conf.Data) *sql.DB {
	t.Helper()

	db, err := data.Open(cfg)
	require.NoError(t, err)
	t.Cleanup(func() { _ = db.Close() })

	return db
}

func column[T any](t *testing.T, db *sql.DB, query string) []T {
	t.Helper()

	rows, err := db.Query(query)
	require.NoError(t, err)
	defer rows.Close()

	var out []T
	for rows.Next() {
		var v T
		require.NoError(t, rows.Scan(&v))
		out = append(out, v)
	}
	require.NoError(t, rows.Err())

	return out
}

func runImport(t *testing.T, cfg conf.Data, args ...string) string {
	t.Helper()

	var out bytes.Buffer
	require.NoError(t, importStrong(context.Background(), cfg, args, &out))

	return out.String()
}

func requireGolden(t *testing.T) {
	t.Helper()

	if _, err := os.Stat(goldenCSV); err != nil {
		if os.Getenv("CI") != "" {
			t.Skip("the Strong export is kept out of git:", err)
		}
		t.Fatal(err)
	}
}

func TestImportStrongGolden(t *testing.T) {
	requireGolden(t)
	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}

	out := runImport(t, cfg, goldenCSV, "--templates-from-history")

	require.True(t, strings.HasPrefix(out, "events: 275 (275 new, 0 skipped)\nworkouts: 7\nsets: 180\ntemplates: 3\nexercises: 21\n"), out)
	require.Contains(t, out, "\nElliptical Machine\tDURATION\n")
	db := openDB(t, cfg)
	for query, want := range map[string]int64{
		"SELECT count(*) FROM sets":                            180,
		"SELECT count(*) FROM workouts":                        7,
		"SELECT count(*) FROM exercises":                       21,
		"SELECT count(*) FROM sets WHERE type = 2":             16,
		"SELECT count(*) FROM workout_exercises":               64,
		"SELECT count(*) FROM template_items":                  28,
		"SELECT count(*) FROM events":                          275,
		"SELECT min(started_at) FROM workouts":                 time.Date(2026, 8, 24, 4, 24, 50, 0, time.UTC).UnixNano(),
		"SELECT count(DISTINCT device_id) FROM events":         1,
		"SELECT count(*) FROM exercises WHERE kind = 1":        18,
		"SELECT count(*) FROM templates WHERE deleted = 0":     3,
		"SELECT count(*) FROM workouts WHERE template_id = ''": 7,
	} {
		require.Equal(t, []int64{want}, column[int64](t, db, query), query)
	}
	require.Equal(t, []string{"import:strong:aee7db6899f746a8fee9ff027e448993473ff41edfc23ff7d5d26f6be9c71166"},
		column[string](t, db, "SELECT DISTINCT device_id FROM events"))
	require.Equal(t, []string{"Elliptical Machine"}, column[string](t, db, "SELECT name FROM exercises WHERE kind = 5"))
	require.Equal(t, []string{"Pull Up", "Triceps Dip"},
		column[string](t, db, "SELECT name FROM exercises WHERE kind = 2 ORDER BY name"))
	require.Equal(t, []string{"legs and arms", "back and biceps", "chest and triceps"},
		column[string](t, db, "SELECT name FROM templates ORDER BY position"))
	require.Equal(t, []time.Duration{
		48 * time.Minute, 54 * time.Minute, 54 * time.Minute, time.Hour + 4*time.Minute,
		58 * time.Minute, time.Hour + 50*time.Minute, time.Hour + 14*time.Minute,
	}, column[time.Duration](t, db, "SELECT finished_at - started_at FROM workouts ORDER BY started_at"))
	imported := dump(t, db)

	out = runImport(t, cfg, goldenCSV, "--templates-from-history")

	require.True(t, strings.HasPrefix(out, "events: 275 (0 new, 275 skipped)\n"), out)
	require.Equal(t, imported, dump(t, db))
	require.Equal(t, []int64{275}, column[int64](t, db, "SELECT count(*) FROM events"))
}

func TestImportStrongTwice(t *testing.T) {
	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}
	path := writeCSV(t, twoWorkoutsCSV)

	out := runImport(t, cfg, path)

	require.Equal(t, "events: 11 (11 new, 0 skipped)\nworkouts: 2\nsets: 4\ntemplates: 0\nexercises: 2\n"+
		"Bench Press\tWEIGHT_REPS\nDip\tBODYWEIGHT_REPS\n", out)
	db := openDB(t, cfg)
	imported := dump(t, db)
	require.Len(t, imported, 11)

	out = runImport(t, cfg, path)

	require.True(t, strings.HasPrefix(out, "events: 11 (0 new, 11 skipped)\n"), out)
	require.Equal(t, imported, dump(t, db))

	out = runImport(t, cfg, path, "--templates-from-history")

	require.True(t, strings.HasPrefix(out, "events: 12 (1 new, 11 skipped)\n"), out)
	withTemplates := dump(t, db)
	require.Subset(t, withTemplates, imported)
	require.Len(t, withTemplates, len(imported)+5)
	require.Equal(t, []int64{12}, column[int64](t, db, "SELECT count(*) FROM events"))
}

func TestImportStrongRestTimer(t *testing.T) {
	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}
	path := writeCSV(t, `Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,Notes,Workout Notes,RPE
2026-09-01 10:00:00,push,1h,Bench Press,W,40.0,10.0,0,0.0,,,
2026-09-01 10:00:00,push,1h,Bench Press,Rest Timer,0,0.0,0,60.0,,,
2026-09-01 10:00:00,push,1h,Bench Press,1,80.0,5.0,0,0.0,,,
2026-09-01 10:00:00,push,1h,Bench Press,Rest Timer,0,0.0,0,150.0,,,
2026-09-01 10:00:00,push,1h,Bench Press,2,80.0,5.0,0,0.0,,,
2026-09-01 10:00:00,push,1h,Bench Press,Rest Timer,0,0.0,0,150.0,,,
2026-09-01 10:00:00,push,1h,Dip,1,0,12.0,0,0.0,,,
2026-09-01 10:00:00,push,1h,Dip,Rest Timer,0,0.0,0,45.0,,,
2026-09-01 10:00:00,push,1h,Plank,1,0,0.0,0,30.0,,,
`)

	out := runImport(t, cfg, path, "--templates-from-history")

	require.Equal(t, "events: 13 (13 new, 0 skipped)\nworkouts: 1\nsets: 5\ntemplates: 1\nexercises: 3\n"+
		"Bench Press\tWEIGHT_REPS\nDip\tBODYWEIGHT_REPS\nPlank\tDURATION\n", out)
	db := openDB(t, cfg)
	require.Equal(t, []string{"Bench Press 1 40", "Bench Press 2 80", "Bench Press 3 80", "Dip 1 0", "Plank 1 0"},
		column[string](t, db, `SELECT x.name || ' ' || s.position || ' ' || CAST(s.weight_kg AS INTEGER)
FROM sets s JOIN workout_exercises we ON we.id = s.workout_exercise_id JOIN exercises x ON x.id = we.exercise_id
ORDER BY we.position, s.position`))
	require.Equal(t, []int64{150, 45, 90}, column[int64](t, db, "SELECT default_rest_sec FROM exercises ORDER BY name"))
	require.Equal(t, []int64{2, 1, 1}, column[int64](t, db, "SELECT target_sets FROM template_items ORDER BY position"))
	require.Equal(t, []string{"0 2 40.0 10 0", "0 1 80.0 5 0", "0 1 80.0 5 0", "1 1 0.0 12 0", "2 1 0.0 0 30"},
		column[string](t, db, `SELECT item_ord || ' ' || type || ' ' || weight_kg || ' ' || reps || ' ' || duration_sec
FROM template_item_sets ORDER BY item_ord, ord`))
	imported := dump(t, db)

	out = runImport(t, cfg, path, "--templates-from-history")

	require.True(t, strings.HasPrefix(out, "events: 13 (0 new, 13 skipped)\n"), out)
	require.Equal(t, imported, dump(t, db))
}

func TestImportStrongBadSetOrder(t *testing.T) {
	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}
	path := writeCSV(t, strings.Replace(twoWorkoutsCSV, ",1,80.0,", ",X,80.0,", 1))

	err := importStrong(context.Background(), cfg, []string{path}, io.Discard)

	require.ErrorContains(t, err, `line 3: Set Order: "X" is neither`)
	db := openDB(t, cfg)
	require.Equal(t, []int64{0}, column[int64](t, db, "SELECT count(*) FROM events"))
	require.Empty(t, dump(t, db))
}

func TestImportStrongNotes(t *testing.T) {
	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}
	path := writeCSV(t, `Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,Notes,Workout Notes,RPE
2026-09-01 10:00:00,push,1h,Bench Press,1,80.0,5.0,0,0.0,,,
2026-09-01 10:00:00,push,1h,Bench Press,2,80.0,5.0,0,0.0,elbows in,slept badly,
2026-09-01 10:00:00,push,1h,Dip,1,0,12.0,0,0.0,,slept badly,
`)

	runImport(t, cfg, path)

	db := openDB(t, cfg)
	require.Equal(t, []string{"slept badly"}, column[string](t, db, "SELECT notes FROM workouts"))
	require.Equal(t, []string{"elbows in", ""},
		column[string](t, db, "SELECT notes FROM workout_exercises ORDER BY position"))
}

func TestImportStrongArgs(t *testing.T) {
	path := writeCSV(t, twoWorkoutsCSV)

	for _, args := range [][]string{{path, "--tz", "UTC"}, {"--tz", "UTC", path}} {
		cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}
		runImport(t, cfg, args...)
		require.Equal(t, []int64{time.Date(2026, 9, 1, 10, 0, 0, 0, time.UTC).UnixNano()},
			column[int64](t, openDB(t, cfg), "SELECT min(started_at) FROM workouts"), args)
	}

	cases := []struct {
		name string
		args []string
		want string
	}{
		{"no path", nil, "want exactly one csv path"},
		{"two paths", []string{path, path}, "want exactly one csv path"},
		{"two paths around a flag", []string{path, "--tz", "UTC", path}, "want exactly one csv path"},
		{"unknown zone", []string{"--tz", "Mars/Olympus", path}, "--tz: unknown time zone Mars/Olympus"},
		{"unknown flag", []string{path, "--dry-run"}, "flag provided but not defined: -dry-run"},
		{"missing file", []string{filepath.Join(t.TempDir(), "absent.csv")}, "no such file or directory"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}

			err := importStrong(context.Background(), cfg, tc.args, io.Discard)

			require.ErrorContains(t, err, tc.want)
			require.NoFileExists(t, cfg.SQLitePath)
		})
	}
}
