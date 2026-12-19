package biz

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

func newMerge(events *fakeStore, history *fakeHistoryStore) *ExerciseMerge {
	return NewExerciseMerge(NewEventLog(events, jsonDecode), history, jsonEncode, "cli:host")
}

func mergeCatalogue() []setlog.Exercise {
	return []setlog.Exercise{
		{ID: "ex-from", Name: "Back Extension", Kind: setlog.ExerciseKindWeightReps, DefaultRestSec: 90, WeightStepKg: 2.5},
		{ID: "ex-into", Name: "Back Extension (Machine)", Kind: setlog.ExerciseKindWeightReps},
	}
}

func TestMergeEvents(t *testing.T) {
	events := &fakeStore{result: setlog.AppendResult{Inserted: 3}}
	history := &fakeHistoryStore{exercises: mergeCatalogue(), seq: 41, wes: map[string][]setlog.WorkoutExercise{
		"ex-from": {
			{ID: "we-1", WorkoutID: "w-1", ExerciseID: "ex-from", Position: 3, SupersetGroup: 1, Notes: "slow"},
			{ID: "we-2", WorkoutID: "w-2", ExerciseID: "ex-from", Position: 1},
		},
	}}
	before := time.Now().UTC()

	report, err := newMerge(events, history).Merge(context.Background(), "ex-from", "ex-into")
	require.NoError(t, err)

	archived := mergeCatalogue()[0]
	archived.Archived = true
	require.Equal(t, setlog.MergeReport{
		From: mergeCatalogue()[0], Into: mergeCatalogue()[1], WorkoutExercises: 2, Archived: true, Events: 3, Inserted: 3,
	}, report)
	require.Len(t, events.appends, 1)
	got := events.appends[0]
	require.Equal(t, []mapped{
		{Kind: setlog.KindWorkoutExercise, Entity: setlog.WorkoutExercise{
			ID: "we-1", WorkoutID: "w-1", ExerciseID: "ex-into", Position: 3, SupersetGroup: 1, Notes: "slow",
		}},
		{Kind: setlog.KindWorkoutExercise, Entity: setlog.WorkoutExercise{ID: "we-2", WorkoutID: "w-2", ExerciseID: "ex-into", Position: 1}},
		{Kind: setlog.KindExercise, Entity: archived},
	}, withoutTime(mappedOf(got)))
	ids := map[string]bool{}
	for i, e := range got {
		require.Equal(t, setlog.OpUpsert, e.Op)
		require.Equal(t, "cli:host", e.DeviceID)
		require.Equal(t, int64(42+i), e.DeviceSeq)
		require.Equal(t, got[0].OccurredAt, e.OccurredAt)
		require.Equal(t, uuid.Version(4), uuid.MustParse(e.EventID).Version())
		ids[e.EventID] = true
	}
	require.Len(t, ids, 3)
	require.False(t, got[0].OccurredAt.Before(before))
	require.False(t, got[0].OccurredAt.After(time.Now().UTC()))
}

func withoutTime(in []mapped) []mapped {
	for i := range in {
		in[i].OccurredAt = time.Time{}
	}

	return in
}

func TestMergeAlreadyArchived(t *testing.T) {
	catalogue := mergeCatalogue()
	catalogue[0].Archived = true
	events := &fakeStore{}

	report, err := newMerge(events, &fakeHistoryStore{exercises: catalogue}).Merge(context.Background(), "ex-from", "ex-into")
	require.NoError(t, err)
	require.False(t, report.Archived)
	require.Zero(t, report.Events)
	require.Empty(t, events.appends)
}

func TestMergeRejects(t *testing.T) {
	cases := []struct {
		name, from, into string
		noExercise       bool
	}{
		{"into itself", "ex-from", "ex-from", false},
		{"unknown from", "ex-typo", "ex-into", true},
		{"unknown into", "ex-from", "ex-typo", true},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			events := &fakeStore{}
			history := &fakeHistoryStore{exercises: mergeCatalogue(), wes: map[string][]setlog.WorkoutExercise{
				"ex-from": {{ID: "we-1", ExerciseID: "ex-from"}},
			}}

			_, err := newMerge(events, history).Merge(context.Background(), tc.from, tc.into)
			require.Error(t, err)
			require.Equal(t, tc.noExercise, errors.Is(err, ErrNoExercise))
			require.Empty(t, events.appends)
		})
	}
}
