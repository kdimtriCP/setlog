package contract

import (
	"bytes"
	"context"
	"fmt"
	"io"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/types/known/timestamppb"

	setlogv1 "github.com/kdimtricp/setlog/server/api/setlog/v1"
	"github.com/kdimtricp/setlog/server/internal/biz"
	"github.com/kdimtricp/setlog/server/internal/data"
	"github.com/kdimtricp/setlog/server/internal/model/setlog"
	"github.com/kdimtricp/setlog/server/internal/service"
)

const (
	phone = "phone:d0000000-0000-4000-8000-000000000001"
	watch = "watch:d0000000-0000-4000-8000-000000000002"
)

type vector struct {
	name        string
	description string
	events      func(t *testing.T) []*setlogv1.Event
}

var vectors = []vector{
	{
		"upsert-later-wins", "Two UPSERTs of one entity: the greater occurred_at wins.",
		func(*testing.T) []*setlogv1.Event {
			return []*setlogv1.Event{
				upsert(1, at(1), exercise(1, "old name")),
				upsert(2, at(2), exercise(1, "new name")),
			}
		},
	},
	{
		"upsert-earlier-loses", "The later UPSERT is delivered first, the earlier one changes nothing.",
		func(*testing.T) []*setlogv1.Event {
			return []*setlogv1.Event{
				upsert(2, at(2), exercise(1, "new name")),
				upsert(1, at(1), exercise(1, "old name")),
			}
		},
	},
	{
		"occurred-at-nanosecond", "One nanosecond of occurred_at decides, against the order of event_id and of delivery.",
		func(*testing.T) []*setlogv1.Event {
			return []*setlogv1.Event{
				upsert(1, at(1).Add(123456789), exercise(1, "one nanosecond later")),
				upsert(2, at(1).Add(123456788), exercise(1, "one nanosecond earlier")),
			}
		},
	},
	{
		"tie-larger-event-id", "Equal occurred_at: the greater event_id wins in both delivery orders.",
		func(*testing.T) []*setlogv1.Event {
			return []*setlogv1.Event{
				upsert(1, at(1), exercise(1, "smaller event_id")),
				upsert(2, at(1), exercise(1, "larger event_id")),
				upsert(4, at(1), exercise(2, "larger event_id")),
				upsert(3, at(1), exercise(2, "smaller event_id")),
			}
		},
	},
	{
		"tie-event-id-mixed-case", "Equal occurred_at: event_id is compared as bytes, so lower case a is greater than upper case B.",
		func(*testing.T) []*setlogv1.Event {
			lower, upper := "a0000000-0000-4000-8000-000000000001", "B0000000-0000-4000-8000-000000000001"
			return []*setlogv1.Event{
				withEventID(lower, upsert(1, at(1), exercise(1, "lower case a"))),
				withEventID(upper, upsert(2, at(1), exercise(1, "upper case B"))),
			}
		},
	},
	{
		"tie-delete-upsert", "Equal occurred_at of a DELETE and an UPSERT: only event_id decides, the operation does not.",
		func(*testing.T) []*setlogv1.Event {
			return []*setlogv1.Event{
				remove(1, at(1), setlogv1.EntityKind_ENTITY_KIND_EXERCISE, exerciseID(1)),
				upsert(2, at(1), exercise(1, "upsert has the larger event_id")),
				remove(4, at(1), setlogv1.EntityKind_ENTITY_KIND_EXERCISE, exerciseID(2)),
				upsert(3, at(1), exercise(2, "delete has the larger event_id")),
			}
		},
	},
	{
		"delete-tombstone", "A later DELETE removes an entity of each of the five kinds, the neighbours stay.",
		deleteTombstone,
	},
	{
		"delete-then-later-upsert", "An UPSERT later than the DELETE revives the entity with the content of that UPSERT.",
		func(*testing.T) []*setlogv1.Event {
			return []*setlogv1.Event{
				upsert(1, at(1), exercise(1, "before")),
				upsert(2, at(1), template(1, "before", item(1, 1), item(2, 2))),
				remove(3, at(2), setlogv1.EntityKind_ENTITY_KIND_EXERCISE, exerciseID(1)),
				remove(4, at(2), setlogv1.EntityKind_ENTITY_KIND_TEMPLATE, templateID(1)),
				upsert(5, at(3), exercise(1, "revived")),
				upsert(6, at(3), template(1, "revived", item(1, 1))),
			}
		},
	},
	{
		"delete-then-earlier-upsert", "An UPSERT earlier than the DELETE does not revive, even when the DELETE arrived before any UPSERT.",
		func(*testing.T) []*setlogv1.Event {
			return []*setlogv1.Event{
				upsert(1, at(1), exercise(1, "first")),
				remove(3, at(3), setlogv1.EntityKind_ENTITY_KIND_EXERCISE, exerciseID(1)),
				upsert(2, at(2), exercise(1, "late edit")),
				remove(5, at(3), setlogv1.EntityKind_ENTITY_KIND_TEMPLATE, templateID(1)),
				upsert(4, at(2), template(1, "never seen", item(1, 1))),
			}
		},
	},
	{
		"out-of-order-delivery", "Children arrive before their parents and an edit before the original.",
		func(*testing.T) []*setlogv1.Event {
			return []*setlogv1.Event{
				upsert(6, at(6), set(1, 1, 1, 55, 5)),
				upsert(4, at(4), set(1, 1, 1, 50, 5)),
				upsert(5, at(5), set(2, 1, 2, 50, 4)),
				upsert(3, at(3), workoutExercise(1, 1, 1, 1)),
				upsert(7, at(7), finished(workout(1, day(1)))),
				upsert(2, at(2), workout(1, day(1))),
				upsert(1, at(1), exercise(1, "Squat")),
			}
		},
	},
	{
		"duplicate-event-id", "A repeated event_id is a no-op, also when the repeat carries other content and a later occurred_at.",
		func(*testing.T) []*setlogv1.Event {
			return []*setlogv1.Event{
				upsert(1, at(1), exercise(1, "first copy")),
				upsert(1, at(1), exercise(1, "first copy")),
				upsert(1, at(9), exercise(1, "second copy")),
				upsert(2, at(2), exercise(2, "first copy")),
				remove(2, at(9), setlogv1.EntityKind_ENTITY_KIND_EXERCISE, exerciseID(2)),
			}
		},
	},
	{
		"template-items-replaced", "An UPSERT of a template replaces its whole item list; items keep payload order and may repeat an exercise.",
		func(*testing.T) []*setlogv1.Event {
			return []*setlogv1.Event{
				upsert(1, at(1), exercise(1, "Squat")),
				upsert(2, at(1), exercise(2, "Row")),
				upsert(3, at(1), template(1, "Day A", item(1, 1), item(2, 2), item(1, 3))),
				upsert(4, at(1), template(2, "Day B", item(1, 1), item(2, 2), item(1, 3))),
				upsert(5, at(2), template(1, "Day A", item(2, 2), item(2, 1))),
				upsert(6, at(2), template(2, "Day B")),
			}
		},
	},
	{
		"template-item-sets", "Items carry a set list next to items without one; an UPSERT replaces the sets with the item list.",
		func(*testing.T) []*setlogv1.Event {
			return []*setlogv1.Event{
				upsert(1, at(1), exercise(1, "Squat")),
				upsert(2, at(1), exercise(2, "Row")),
				upsert(3, at(1), template(1, "Day A", itemWithSets(), item(2, 2))),
				upsert(4, at(1), template(2, "Day B", itemWithSets())),
				upsert(5, at(2), template(2, "Day B", item(1, 1))),
			}
		},
	},
	{
		"workout-activity", "Activities carry kind, distance and source and have no sets; a later UPSERT replaces all three, a DELETE removes the activity.",
		func(*testing.T) []*setlogv1.Event {
			yoga := setlogv1.ActivityKind_ACTIVITY_KIND_YOGA
			return append(twoWorkouts(),
				upsert(20, at(20), activity(3, setlogv1.ActivityKind_ACTIVITY_KIND_RUNNING, 5012.5, "Strava")),
				upsert(21, at(21), activity(4, setlogv1.ActivityKind_ACTIVITY_KIND_WALKING, 1200, "Strava")),
				upsert(22, at(22), activity(4, yoga, 0, "")),
				upsert(23, at(23), activity(5, yoga, 0, "")),
				remove(24, at(24), setlogv1.EntityKind_ENTITY_KIND_WORKOUT, workoutID(5)))
		},
	},
	{
		"orphans-workout-deleted", "A workout is deleted without DELETEs for its children: they are not visible and not in last_sets.",
		func(*testing.T) []*setlogv1.Event {
			return append(twoWorkouts(),
				remove(20, at(20), setlogv1.EntityKind_ENTITY_KIND_WORKOUT, workoutID(2)))
		},
	},
	{
		"orphans-workout-revived", "The deleted workout is revived: its children, never deleted themselves, are visible again.",
		func(*testing.T) []*setlogv1.Event {
			return append(twoWorkouts(),
				remove(20, at(20), setlogv1.EntityKind_ENTITY_KIND_WORKOUT, workoutID(2)),
				upsert(21, at(21), finished(workout(2, day(2)))))
		},
	},
	{
		"orphans-parent-missing", "A workout exercise and sets whose parent never arrived are not visible.",
		func(*testing.T) []*setlogv1.Event {
			return append(twoWorkouts(),
				upsert(20, at(20), workoutExercise(9, 9, 1, 1)),
				upsert(21, at(21), set(9, 9, 1, 90, 1)),
				upsert(22, at(22), set(8, 8, 1, 80, 1)),
				upsert(23, at(23), workoutExercise(7, 1, 9, 2)),
				upsert(24, at(24), set(7, 7, 1, 70, 1)))
		},
	},
	{
		"orphans-exercise-deleted", "A deleted exercise hides its workout exercises and sets, an archived one does not.",
		func(*testing.T) []*setlogv1.Event {
			archived := exercise(2, "archived")
			archived.Archived = true
			return append(twoWorkouts(),
				upsert(20, at(20), exercise(2, "in use")),
				upsert(21, at(21), workoutExercise(3, 1, 2, 2)),
				upsert(22, at(22), set(5, 3, 1, 30, 10)),
				upsert(23, at(23), archived),
				remove(24, at(24), setlogv1.EntityKind_ENTITY_KIND_EXERCISE, exerciseID(1)))
		},
	},
	{
		"last-sets-latest-workout", "last_sets holds the completed sets of the latest workout, ordered by workout exercise position, then set position.",
		lastSetsLatestWorkout,
	},
	{
		"last-sets-tie-started-at", "Two workouts with equal started_at: the greater workout id is the last one.",
		func(*testing.T) []*setlogv1.Event {
			return append(twoWorkouts(),
				upsert(20, at(20), finished(workout(1, day(2)))))
		},
	},
	{
		"last-sets-open-workout", "A workout without finished_at counts for last_sets.",
		func(*testing.T) []*setlogv1.Event {
			return append(twoWorkouts(),
				upsert(20, at(20), workout(3, day(3))),
				upsert(21, at(21), workoutExercise(3, 3, 1, 1)),
				upsert(22, at(22), set(5, 3, 1, 70, 3)))
		},
	},
	{
		"last-sets-set-edited", "An edit of a set of the last workout shows in last_sets.",
		func(*testing.T) []*setlogv1.Event {
			return append(twoWorkouts(),
				upsert(20, at(20), set(3, 2, 1, 62.5, 6)))
		},
	},
	{
		"last-sets-set-deleted", "Deleting one of two sets leaves the other; deleting the only set falls back to the previous workout.",
		func(*testing.T) []*setlogv1.Event {
			return append(twoWorkouts(),
				upsert(20, at(20), exercise(2, "Row")),
				upsert(21, at(21), workoutExercise(3, 1, 2, 2)),
				upsert(22, at(22), set(5, 3, 1, 40, 10)),
				upsert(23, at(23), workoutExercise(4, 2, 2, 2)),
				upsert(24, at(24), set(6, 4, 1, 45, 10)),
				remove(25, at(25), setlogv1.EntityKind_ENTITY_KIND_SET, setID(4)),
				remove(26, at(26), setlogv1.EntityKind_ENTITY_KIND_SET, setID(6)))
		},
	},
	{
		"last-sets-workout-moved", "An edit of started_at makes the other workout the last one.",
		func(*testing.T) []*setlogv1.Event {
			return append(twoWorkouts(),
				upsert(20, at(20), finished(workout(1, day(3)))))
		},
	},
	{
		"last-sets-exercise-merged", "exercise_id of a workout exercise is rewritten and the source archived: the sets move to the target.",
		func(*testing.T) []*setlogv1.Event {
			archived := exercise(1, "Squat")
			archived.Archived = true
			return append(twoWorkouts(),
				upsert(20, at(20), exercise(2, "Barbell Squat")),
				upsert(21, at(21), workoutExercise(1, 1, 2, 1)),
				upsert(22, at(21), workoutExercise(2, 2, 2, 1)),
				upsert(23, at(21), archived))
		},
	},
	{
		"import-strong", "A whole Strong import with templates from history, built from a synthetic CSV.",
		importStrong,
	},
}

func deleteTombstone(*testing.T) []*setlogv1.Event {
	return []*setlogv1.Event{
		upsert(1, at(1), exercise(1, "stays")),
		upsert(2, at(1), exercise(2, "deleted")),
		upsert(3, at(1), template(1, "stays", item(1, 1))),
		upsert(4, at(1), template(2, "deleted", item(1, 1))),
		upsert(5, at(1), workout(1, day(1))),
		upsert(6, at(1), workout(2, day(2))),
		upsert(7, at(1), workoutExercise(1, 1, 1, 1)),
		upsert(8, at(1), workoutExercise(2, 1, 1, 2)),
		upsert(9, at(1), set(1, 1, 1, 50, 5)),
		upsert(10, at(1), set(2, 1, 2, 50, 4)),
		remove(11, at(2), setlogv1.EntityKind_ENTITY_KIND_EXERCISE, exerciseID(2)),
		remove(12, at(2), setlogv1.EntityKind_ENTITY_KIND_TEMPLATE, templateID(2)),
		remove(13, at(2), setlogv1.EntityKind_ENTITY_KIND_WORKOUT, workoutID(2)),
		remove(14, at(2), setlogv1.EntityKind_ENTITY_KIND_WORKOUT_EXERCISE, workoutExerciseID(2)),
		remove(15, at(2), setlogv1.EntityKind_ENTITY_KIND_SET, setID(2)),
	}
}

func lastSetsLatestWorkout(*testing.T) []*setlogv1.Event {
	open := set(9, 4, 3, 100, 1)
	open.CompletedAt = nil

	return append(twoWorkouts(),
		upsert(20, at(20), finished(workout(3, day(3)))),
		upsert(21, at(21), workoutExercise(3, 3, 1, 2)),
		upsert(22, at(22), workoutExercise(4, 3, 1, 1)),
		upsert(23, at(23), set(5, 3, 1, 75, 3)),
		upsert(24, at(24), set(6, 4, 2, 72.5, 4)),
		upsert(25, at(25), set(7, 4, 1, 70, 5)),
		upsert(26, at(26), open),
		upsert(27, at(27), workout(4, day(4))),
		upsert(28, at(28), workoutExercise(5, 4, 1, 1)),
	)
}

func twoWorkouts() []*setlogv1.Event {
	return []*setlogv1.Event{
		upsert(1, at(1), exercise(1, "Squat")),
		upsert(2, at(2), finished(workout(1, day(1)))),
		upsert(3, at(3), workoutExercise(1, 1, 1, 1)),
		upsert(4, at(4), set(1, 1, 1, 50, 5)),
		upsert(5, at(5), set(2, 1, 2, 50, 4)),
		upsert(6, at(6), finished(workout(2, day(2)))),
		upsert(7, at(7), workoutExercise(2, 2, 1, 1)),
		upsert(8, at(8), set(3, 2, 1, 60, 5)),
		upsert(9, at(9), set(4, 2, 2, 60, 4)),
	}
}

func at(sec int) time.Time {
	return time.Date(2026, 3, 31, 8, 0, sec, 0, time.UTC)
}

func day(n int) time.Time {
	return time.Date(2026, 3, n, 7, 0, 0, 0, time.UTC)
}

func numberedID(prefix string, n int) string {
	return fmt.Sprintf("%s-0000-4000-8000-%012d", prefix, n)
}

func exerciseID(n int) string        { return numberedID("10000000", n) }
func templateID(n int) string        { return numberedID("20000000", n) }
func workoutID(n int) string         { return numberedID("30000000", n) }
func workoutExerciseID(n int) string { return numberedID("40000000", n) }
func setID(n int) string             { return numberedID("50000000", n) }

func exercise(n int, name string) *setlogv1.Exercise {
	return &setlogv1.Exercise{
		Id: exerciseID(n), Name: name, Kind: setlogv1.ExerciseKind_EXERCISE_KIND_WEIGHT_REPS,
		DefaultRestSec: 90, WeightStepKg: 2.5,
	}
}

func item(exercise int, position int32) *setlogv1.TemplateItem {
	return &setlogv1.TemplateItem{
		ExerciseId: exerciseID(exercise), Position: position, TargetSets: 3, TargetReps: 8, RestSec: 120,
	}
}

func itemWithSets() *setlogv1.TemplateItem {
	x := item(1, 1)
	x.Sets = []*setlogv1.TemplateSet{
		{Type: setlogv1.SetType_SET_TYPE_WARMUP, WeightKg: 40, Reps: 10},
		{Type: setlogv1.SetType_SET_TYPE_NORMAL, WeightKg: 62.5, Reps: 8},
		{Type: setlogv1.SetType_SET_TYPE_NORMAL, DurationSec: 600, DistanceM: 2000.5},
	}

	return x
}

func template(n int, name string, items ...*setlogv1.TemplateItem) *setlogv1.Template {
	return &setlogv1.Template{Id: templateID(n), Name: name, Position: int32(n), Items: items}
}

func workout(n int, started time.Time) *setlogv1.Workout {
	return &setlogv1.Workout{Id: workoutID(n), Name: "Legs", StartedAt: timestamppb.New(started)}
}

func finished(w *setlogv1.Workout) *setlogv1.Workout {
	w.FinishedAt = timestamppb.New(w.GetStartedAt().AsTime().Add(time.Hour))

	return w
}

func activity(n int, kind setlogv1.ActivityKind, distanceM float64, source string) *setlogv1.Workout {
	w := finished(workout(n, day(n)))
	w.Name, w.Activity, w.DistanceM, w.Source = "Activity", kind, distanceM, source

	return w
}

func workoutExercise(n, workout, exercise int, position int32) *setlogv1.WorkoutExercise {
	return &setlogv1.WorkoutExercise{
		Id: workoutExerciseID(n), WorkoutId: workoutID(workout), ExerciseId: exerciseID(exercise), Position: position,
	}
}

func set(n, workoutExercise int, position int32, kg float64, reps int32) *setlogv1.Set {
	return &setlogv1.Set{
		Id: setID(n), WorkoutExerciseId: workoutExerciseID(workoutExercise), Position: position,
		Type: setlogv1.SetType_SET_TYPE_NORMAL, WeightKg: kg, Reps: reps,
		CompletedAt: timestamppb.New(day(1).Add(time.Duration(n) * time.Minute)),
	}
}

func event(n int, occurred time.Time, op setlogv1.Op, kind setlogv1.EntityKind, entityID string) *setlogv1.Event {
	return &setlogv1.Event{
		EventId: numberedID("e0000000", n), DeviceId: watch, DeviceSeq: int64(n),
		OccurredAt: timestamppb.New(occurred), Op: op, Kind: kind, EntityId: entityID,
	}
}

func remove(n int, occurred time.Time, kind setlogv1.EntityKind, entityID string) *setlogv1.Event {
	return event(n, occurred, setlogv1.Op_OP_DELETE, kind, entityID)
}

func upsert(n int, occurred time.Time, entity interface{ GetId() string }) *setlogv1.Event {
	e := event(n, occurred, setlogv1.Op_OP_UPSERT, setlogv1.EntityKind_ENTITY_KIND_UNSPECIFIED, entity.GetId())
	switch m := entity.(type) {
	case *setlogv1.Exercise:
		e.Kind, e.Payload = setlogv1.EntityKind_ENTITY_KIND_EXERCISE, &setlogv1.Event_Exercise{Exercise: m}
	case *setlogv1.Template:
		e.Kind, e.Payload = setlogv1.EntityKind_ENTITY_KIND_TEMPLATE, &setlogv1.Event_Template{Template: m}
	case *setlogv1.Workout:
		e.Kind, e.Payload = setlogv1.EntityKind_ENTITY_KIND_WORKOUT, &setlogv1.Event_Workout{Workout: m}
	case *setlogv1.WorkoutExercise:
		e.Kind, e.Payload = setlogv1.EntityKind_ENTITY_KIND_WORKOUT_EXERCISE, &setlogv1.Event_WorkoutExercise{WorkoutExercise: m}
	case *setlogv1.Set:
		e.Kind, e.Payload = setlogv1.EntityKind_ENTITY_KIND_SET, &setlogv1.Event_Set{Set: m}
	}

	return e
}

func withEventID(id string, e *setlogv1.Event) *setlogv1.Event {
	e.EventId = id

	return e
}

func importStrong(t *testing.T) []*setlogv1.Event {
	t.Helper()

	db := openDatabase(t)
	log := biz.NewEventLog(data.NewEventStore(db), service.DecodePayload)
	imp := service.NewStrongImportService(biz.NewStrongImport(log, service.EncodePayload))
	opts := setlog.ImportOptions{Location: time.UTC, TemplatesFromHistory: true}
	require.NoError(t, imp.Import(context.Background(), bytes.NewBufferString(strongCSV()), opts, io.Discard))

	page, err := syncService(db).Pull(context.Background(), &setlogv1.PullRequest{Limit: 1000})
	require.NoError(t, err)
	require.False(t, page.GetHasMore())
	for _, e := range page.GetEvents() {
		e.ServerSeq = 0
	}

	return page.GetEvents()
}

func strongCSV() string {
	routines := []struct {
		name      string
		exercises []string
	}{
		{"day one", []string{"Lift A", "Lift B", "Lift C", "Lift D", "Bodyweight A", "Timed A"}},
		{"day two", []string{"Lift E", "Lift F", "Lift G", "Lift A", "Bodyweight B", "Distance A"}},
		{"day three", []string{"Lift H", "Lift I", "Lift J", "Lift K", "Bodyweight A", "Timed A"}},
	}

	var b strings.Builder
	b.WriteString("Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,RPE\n")
	for w := range 7 {
		routine := routines[w%len(routines)]
		start := time.Date(2026, 1, 5+2*w, 7, 30, w, 0, time.UTC).Format(time.DateTime)
		for x, name := range routine.exercises {
			for i, order := range []string{"W", "1", "2", "3", "D"} {
				fmt.Fprintf(&b, "%s,\"%s \",1h %dm,%q,%s,%s\n",
					start, routine.name, w, name, order, strongNumbers(name, w, x, i))
			}
		}
	}

	return b.String()
}

func strongNumbers(name string, workout, exercise, row int) string {
	switch {
	case strings.HasPrefix(name, "Bodyweight"):
		return fmt.Sprintf("0,%d.0,0,0.0,", 12-row)
	case strings.HasPrefix(name, "Timed"):
		return fmt.Sprintf("0,0.0,0,%d.0,", 60*(row+1))
	case strings.HasPrefix(name, "Distance"):
		return fmt.Sprintf("0,0.0,%d.5,%d.0,", 100*(row+1), 60*(row+1))
	default:
		return fmt.Sprintf("%.1f,%d.0,0,0.0,%d", 20+10*float64(exercise)+2.5*float64(workout+row), 10-row, 6+row%3)
	}
}
