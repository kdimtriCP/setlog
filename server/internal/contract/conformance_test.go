package contract

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/encoding/protojson"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/timestamppb"

	setlogv1 "github.com/kdimtricp/setlog/server/api/setlog/v1"
	"github.com/kdimtricp/setlog/server/internal/biz"
	"github.com/kdimtricp/setlog/server/internal/conf"
	"github.com/kdimtricp/setlog/server/internal/data"
	"github.com/kdimtricp/setlog/server/internal/model/setlog"
	"github.com/kdimtricp/setlog/server/internal/service"
)

var update = flag.Bool("update", false, "rewrite the conformance vectors")

const vectorsDir = "../../../apple/WTCore/Tests/Vectors"

const liveExercises = `
SELECT e.payload FROM exercises x JOIN events e ON e.event_id = x.event_id
WHERE x.deleted = 0 ORDER BY x.id`

const liveTemplates = `
SELECT e.payload FROM templates t JOIN events e ON e.event_id = t.event_id
WHERE t.deleted = 0 ORDER BY t.id`

const liveWorkouts = `
SELECT e.payload FROM workouts w JOIN events e ON e.event_id = w.event_id
WHERE w.deleted = 0 ORDER BY w.id`

const liveWorkoutExercises = `
SELECT e.payload FROM workout_exercises we JOIN events e ON e.event_id = we.event_id
JOIN workouts w ON w.id = we.workout_id AND w.deleted = 0
JOIN exercises x ON x.id = we.exercise_id AND x.deleted = 0
WHERE we.deleted = 0 ORDER BY we.id`

const liveSets = `
SELECT e.payload FROM sets s JOIN events e ON e.event_id = s.event_id
JOIN workout_exercises we ON we.id = s.workout_exercise_id AND we.deleted = 0
JOIN workouts w ON w.id = we.workout_id AND w.deleted = 0
JOIN exercises x ON x.id = we.exercise_id AND x.deleted = 0
WHERE s.deleted = 0 ORDER BY s.id`

type state struct {
	logEvents        int64
	exercises        []string
	templates        []string
	workouts         []string
	workoutExercises []string
	sets             []string
	lastSets         []string
}

func TestConformanceVectors(t *testing.T) {
	for _, v := range vectors {
		t.Run(v.name, func(t *testing.T) {
			events := v.events(t)
			db := openDatabase(t)
			push(t, db, events)
			got := render(t, v, events, readState(t, db))

			path := filepath.Join(vectorsDir, v.name+".json")
			if *update {
				require.NoError(t, os.MkdirAll(vectorsDir, 0o755))
				require.NoError(t, os.WriteFile(path, []byte(got), 0o644))
				return
			}

			want, err := os.ReadFile(path)
			require.NoError(t, err)
			require.Equal(t, string(want), got)
		})
	}
}

func TestConformanceVectorFiles(t *testing.T) {
	want := make([]string, 0, len(vectors))
	for _, v := range vectors {
		want = append(want, v.name+".json")
	}
	slices.Sort(want)

	entries, err := os.ReadDir(vectorsDir)
	require.NoError(t, err)
	got := make([]string, 0, len(entries))
	for _, e := range entries {
		got = append(got, e.Name())
	}

	require.Equal(t, want, got)
}

func openDatabase(t *testing.T) *sql.DB {
	t.Helper()

	db, err := data.Open(conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")})
	require.NoError(t, err)
	t.Cleanup(func() { require.NoError(t, db.Close()) })
	require.NoError(t, data.Migrate(context.Background(), db))

	return db
}

func syncService(db *sql.DB) *service.SyncService {
	log := biz.NewEventLog(data.NewEventStore(db), service.DecodePayload)

	return service.NewSyncService(biz.NewSync(log, data.NewCursorStore(db), data.NewSyncStatsStore(db)))
}

func push(t *testing.T, db *sql.DB, events []*setlogv1.Event) {
	t.Helper()

	_, err := syncService(db).Push(context.Background(), &setlogv1.PushRequest{DeviceId: phone, Events: events})
	require.NoError(t, err)
}

func readState(t *testing.T, db *sql.DB) state {
	t.Helper()

	history := data.NewHistoryStore(db)
	summary, err := biz.NewHistoryReader(history).Summary(context.Background())
	require.NoError(t, err)

	s := state{
		logEvents:        summary.LogEvents,
		exercises:        live(t, db, liveExercises, &setlogv1.Exercise{}),
		templates:        live(t, db, liveTemplates, &setlogv1.Template{}),
		workouts:         live(t, db, liveWorkouts, &setlogv1.Workout{}),
		workoutExercises: live(t, db, liveWorkoutExercises, &setlogv1.WorkoutExercise{}),
		sets:             live(t, db, liveSets, &setlogv1.Set{}),
		lastSets:         lastSetsLines(t, summary.LastSets),
	}
	requireServerReadsAgree(t, history, s)

	return s
}

func live(t *testing.T, db *sql.DB, query string, into proto.Message) []string {
	t.Helper()

	rows, err := db.Query(query)
	require.NoError(t, err)
	defer rows.Close()

	var lines []string
	for rows.Next() {
		var payload []byte
		require.NoError(t, rows.Scan(&payload))
		require.NoError(t, proto.Unmarshal(payload, into))
		lines = append(lines, line(t, into))
	}
	require.NoError(t, rows.Err())

	return lines
}

func lastSetsLines(t *testing.T, byExercise map[string]setlog.LastSets) []string {
	t.Helper()

	var lines []string
	for _, last := range byExercise {
		m := &setlogv1.LastSets{ExerciseId: last.ExerciseID, WorkoutDate: timestamppb.New(last.WorkoutDate)}
		for _, s := range last.Sets {
			set := &setlogv1.Set{}
			unmarshalEntity(t, s, set)
			m.Sets = append(m.Sets, set)
		}
		lines = append(lines, line(t, m))
	}
	slices.Sort(lines)

	return lines
}

func requireServerReadsAgree(t *testing.T, history *data.HistoryStore, s state) {
	t.Helper()

	exercises, err := history.Exercises(context.Background())
	require.NoError(t, err)
	var projected []string
	for _, x := range exercises {
		projected = append(projected, entityLine(t, x, &setlogv1.Exercise{}))
	}
	require.ElementsMatch(t, s.exercises, projected)

	logged, err := history.CompletedSets(context.Background())
	require.NoError(t, err)
	var completed []string
	for _, l := range logged {
		completed = append(completed, entityLine(t, l.Set, &setlogv1.Set{}))
		require.Contains(t, s.workoutExercises, entityLine(t, l.WorkoutExercise, &setlogv1.WorkoutExercise{}))
		require.Contains(t, s.workouts, entityLine(t, l.Workout, &setlogv1.Workout{}))
	}
	var visible []string
	for _, set := range s.sets {
		if strings.Contains(set, `"completedAt"`) {
			visible = append(visible, set)
		}
	}
	require.ElementsMatch(t, visible, completed)
}

func unmarshalEntity(t *testing.T, entity setlog.Entity, into proto.Message) {
	t.Helper()

	payload, err := service.EncodePayload(entity)
	require.NoError(t, err)
	require.NoError(t, proto.Unmarshal(payload, into))
}

func entityLine(t *testing.T, entity setlog.Entity, into proto.Message) string {
	t.Helper()
	unmarshalEntity(t, entity, into)

	return line(t, into)
}

func line(t *testing.T, m proto.Message) string {
	t.Helper()

	raw, err := protojson.Marshal(m)
	require.NoError(t, err)
	var compact bytes.Buffer
	require.NoError(t, json.Compact(&compact, raw))

	return compact.String()
}

func render(t *testing.T, v vector, events []*setlogv1.Event, s state) string {
	t.Helper()

	delivered := make([]string, 0, len(events))
	for _, e := range events {
		delivered = append(delivered, line(t, e))
	}

	var b strings.Builder
	fmt.Fprintf(&b, "{\n  \"name\": %q,\n  \"description\": %q,\n", v.name, v.description)
	fmt.Fprintf(&b, "  \"events\": %s,\n", list(delivered, "  "))
	fmt.Fprintf(&b, "  \"expected\": {\n    \"logEvents\": %d,\n", s.logEvents)
	fmt.Fprintf(&b, "    \"exercises\": %s,\n", list(s.exercises, "    "))
	fmt.Fprintf(&b, "    \"templates\": %s,\n", list(s.templates, "    "))
	fmt.Fprintf(&b, "    \"workouts\": %s,\n", list(s.workouts, "    "))
	fmt.Fprintf(&b, "    \"workoutExercises\": %s,\n", list(s.workoutExercises, "    "))
	fmt.Fprintf(&b, "    \"sets\": %s,\n", list(s.sets, "    "))
	fmt.Fprintf(&b, "    \"lastSets\": %s\n  }\n}\n", list(s.lastSets, "    "))
	require.True(t, json.Valid([]byte(b.String())))

	return b.String()
}

func list(lines []string, indent string) string {
	if len(lines) == 0 {
		return "[]"
	}
	inner := "\n" + indent + "  "

	return "[" + inner + strings.Join(lines, ","+inner) + "\n" + indent + "]"
}
