package service

import (
	"bytes"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

func exportRows() []setlog.HistoryRow {
	pull := time.Date(2026, 9, 1, 7, 5, 0, 0, time.UTC)
	row := func(start time.Time, workout string, d time.Duration, exercise string, typ setlog.SetType) setlog.HistoryRow {
		return setlog.HistoryRow{LocalStart: start, WorkoutName: workout, Duration: d, ExerciseName: exercise, Type: typ}
	}
	rows := []setlog.HistoryRow{
		row(sampleStart, "legs and arms", 48*time.Minute, "Squat (Barbell)", setlog.SetTypeWarmup),
		row(sampleStart, "legs and arms", 48*time.Minute, "Squat (Barbell)", setlog.SetTypeNormal),
		row(sampleStart, "legs and arms", 48*time.Minute, "Squat (Barbell)", setlog.SetTypeDrop),
		row(sampleStart, "legs and arms", 48*time.Minute, "Squat (Barbell)", setlog.SetTypeNormal),
		row(sampleStart, "legs and arms", 48*time.Minute, "Elliptical Machine", setlog.SetTypeNormal),
		row(pull, "back, biceps", time.Hour+4*time.Minute, `Pull Up "wide"`, setlog.SetTypeFailure),
		row(pull, "back, biceps", time.Hour+4*time.Minute, `Pull Up "wide"`, setlog.SetTypeNormal),
	}
	rows[0].WeightKg, rows[0].Reps = 20, 10
	rows[1].WeightKg, rows[1].Reps, rows[1].RPE = 50, 8, 8.5
	rows[2].WeightKg, rows[2].Reps = 12.5, 12
	rows[4].DurationSec, rows[4].DistanceM = 600, 1200.5
	rows[5].Reps = 7
	rows[6].Reps = 5

	return rows
}

func TestEncodeStrongCSV(t *testing.T) {
	var out bytes.Buffer
	require.NoError(t, encodeStrongCSV(&out, exportRows()))

	require.Equal(t, strongHeader+
		"2026-08-24 06:24:50,legs and arms,48m,Squat (Barbell),W,20.0,10.0,0.0,0.0,\n"+
		"2026-08-24 06:24:50,legs and arms,48m,Squat (Barbell),1,50.0,8.0,0.0,0.0,8.5\n"+
		"2026-08-24 06:24:50,legs and arms,48m,Squat (Barbell),D,12.5,12.0,0.0,0.0,\n"+
		"2026-08-24 06:24:50,legs and arms,48m,Squat (Barbell),2,0.0,0.0,0.0,0.0,\n"+
		"2026-08-24 06:24:50,legs and arms,48m,Elliptical Machine,1,0.0,0.0,1200.5,600.0,\n"+
		`2026-09-01 07:05:00,"back, biceps",1h 4m,"Pull Up ""wide""",F,0.0,7.0,0.0,0.0,`+"\n"+
		`2026-09-01 07:05:00,"back, biceps",1h 4m,"Pull Up ""wide""",1,0.0,5.0,0.0,0.0,`+"\n",
		out.String())
}

func TestEncodeStrongCSVEmpty(t *testing.T) {
	var out bytes.Buffer
	require.NoError(t, encodeStrongCSV(&out, nil))
	require.Equal(t, strongHeader, out.String())
}

func TestFormatStrongDuration(t *testing.T) {
	for d, want := range map[time.Duration]string{
		48 * time.Minute:                         "48m",
		48*time.Minute + 59*time.Second:          "48m",
		time.Hour + 4*time.Minute:                "1h 4m",
		time.Hour + 50*time.Minute:               "1h 50m",
		2 * time.Hour:                            "2h",
		30 * time.Second:                         "0m",
		0:                                        "0m",
		-5 * time.Minute:                         "0m",
		25*time.Hour + time.Minute + time.Second: "25h 1m",
	} {
		require.Equal(t, want, formatStrongDuration(d), d.String())
	}
}

func TestStrongCSVRoundTrip(t *testing.T) {
	var out bytes.Buffer
	require.NoError(t, encodeStrongCSV(&out, exportRows()))

	h, err := decodeStrongCSV(out.Bytes())
	require.NoError(t, err)
	require.Equal(t, setlog.History{Rows: exportRows()}, h)
}
