package main

import (
	"bytes"
	"context"
	"database/sql"
	"io"
	"path/filepath"
	"strconv"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/biz"
	"github.com/kdimtricp/setlog/server/internal/conf"
)

const setsUnder = `
SELECT count(*) FROM sets s
JOIN workout_exercises we ON we.id = s.workout_exercise_id
JOIN exercises x ON x.id = we.exercise_id
WHERE x.name = '`

func runMerge(t *testing.T, cfg conf.Data, from, into string) string {
	t.Helper()

	var out bytes.Buffer
	require.NoError(t, mergeExercise(context.Background(), cfg, []string{from, into}, "box", &out))

	return out.String()
}

func exerciseID(t *testing.T, db *sql.DB, name string) string {
	t.Helper()

	ids := column[string](t, db, "SELECT id FROM exercises WHERE name = '"+name+"'")
	require.Len(t, ids, 1, name)

	return ids[0]
}

func requireMerge(t *testing.T, source, from, into string, active int, events int64) {
	t.Helper()
	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}
	runImport(t, cfg, source)
	db := openDB(t, cfg)
	fromID, intoID := exerciseID(t, db, from), exerciseID(t, db, into)
	fromSets := column[int64](t, db, setsUnder+from+"'")[0]
	intoSets := column[int64](t, db, setsUnder+into+"'")[0]
	wes := column[int64](t, db, "SELECT count(*) FROM workout_exercises WHERE exercise_id = '"+fromID+"'")[0]
	require.Positive(t, fromSets)

	out := runMerge(t, cfg, fromID, intoID)

	require.Equal(t, from+" → "+into+": "+itoa(wes)+" workout exercises moved, "+from+" archived; events: "+
		itoa(wes+1)+" ("+itoa(wes+1)+" new)\n", out)
	require.Equal(t, []int64{wes + 1}, column[int64](t, db, "SELECT count(*) FROM events WHERE device_id = 'cli:box'"))
	require.Equal(t, []int64{events + wes + 1}, column[int64](t, db, "SELECT count(*) FROM events"))
	require.Equal(t, []int64{0}, column[int64](t, db, setsUnder+from+"'"))
	require.Equal(t, []int64{fromSets + intoSets}, column[int64](t, db, setsUnder+into+"'"))
	summary := runVerify(t, cfg)
	require.Contains(t, summary, "\nexercises: "+itoa(int64(active))+" active, 1 archived\n")
	require.Contains(t, summary, "\n"+from+" → WEIGHT_REPS · "+fromID+" · archived\n    last —\n")

	merged := dump(t, db)
	require.NoError(t, rebuildProjections(context.Background(), cfg))
	require.Equal(t, merged, dump(t, db))
	require.Equal(t, summary, runVerify(t, cfg))

	out = runMerge(t, cfg, fromID, intoID)
	require.Equal(t, from+" → "+into+": 0 workout exercises moved, "+from+" already archived; events: 0 (0 new)\n", out)
	require.Equal(t, merged, dump(t, db))
}

func itoa(n int64) string {
	return strconv.FormatInt(n, 10)
}

func TestMergeExerciseGolden(t *testing.T) {
	requireGolden(t)
	requireMerge(t, goldenCSV, "Back Extension", "Back Extension (Machine)", 20, 272)
}

func TestMergeExercise(t *testing.T) {
	requireMerge(t, writeCSV(t, twoWorkoutsCSV+
		"2026-09-03 10:00:00,push,50m,Bench Press (Smith),1,60.0,8.0,0,0.0,\n"),
		"Bench Press (Smith)", "Bench Press", 2, 14)
}

func TestMergeExerciseArgs(t *testing.T) {
	for _, args := range [][]string{nil, {"ex-1"}, {"ex-1", "ex-2", "ex-3"}} {
		cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}

		err := mergeExercise(context.Background(), cfg, args, "box", io.Discard)

		require.ErrorContains(t, err, "want <from-id> <into-id>")
		require.NoFileExists(t, cfg.SQLitePath)
	}

	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}
	runImport(t, cfg, writeCSV(t, twoWorkoutsCSV))
	db := openDB(t, cfg)

	err := mergeExercise(context.Background(), cfg, []string{"ex-typo", exerciseID(t, db, "Dip")}, "box", io.Discard)

	require.ErrorIs(t, err, biz.ErrNoExercise)
	require.Equal(t, []int64{11}, column[int64](t, db, "SELECT count(*) FROM events"))
}
