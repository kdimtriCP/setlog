package setlog

import (
	"testing"

	"github.com/stretchr/testify/require"
)

func TestOpTextIsStable(t *testing.T) {
	require.Equal(t, "upsert", OpUpsert.String())
	require.Equal(t, "delete", OpDelete.String())
}

func TestEntityKindTextIsStable(t *testing.T) {
	want := map[EntityKind]string{
		KindExercise:        "exercise",
		KindTemplate:        "template",
		KindWorkout:         "workout",
		KindWorkoutExercise: "workout_exercise",
		KindSet:             "set",
	}
	for kind, text := range want {
		require.Equal(t, text, kind.String())
	}
}

func TestParseRoundTrip(t *testing.T) {
	for _, op := range []Op{OpUpsert, OpDelete} {
		got, err := ParseOp(op.String())
		require.NoError(t, err)
		require.Equal(t, op, got)
	}
	for _, kind := range []EntityKind{KindExercise, KindTemplate, KindWorkout, KindWorkoutExercise, KindSet} {
		got, err := ParseEntityKind(kind.String())
		require.NoError(t, err)
		require.Equal(t, kind, got)
	}
}

func TestParseRejectsUnknown(t *testing.T) {
	for _, text := range []string{"", "nonsense", "unspecified"} {
		_, err := ParseOp(text)
		require.Error(t, err)

		_, err = ParseEntityKind(text)
		require.Error(t, err)
	}
}
