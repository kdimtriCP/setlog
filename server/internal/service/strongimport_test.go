package service

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/biz"
	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

const strongHeader = "Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,RPE\n"

const strongSample = strongHeader +
	`2026-08-24 06:24:50,"legs and arms ",48m,"Squat (Barbell)",W,20.0,10.0,0,0.0,
2026-08-24 06:24:50,"legs and arms ",48m,"Squat (Barbell)",1,50.0,8.0,0,0.0,
2026-08-24 06:24:50,"legs and arms ",48m,"Elliptical Machine",1,0,0.0,0,600.0,
`

const strongGoodRow = "2026-08-24 06:24:50,legs,48m,Squat,1,50.0,8.0,0,0.0,\n"

var sampleStart = time.Date(2026, 8, 24, 6, 24, 50, 0, time.UTC)

func sampleRows() []setlog.HistoryRow {
	return []setlog.HistoryRow{
		{
			LocalStart: sampleStart, WorkoutName: "legs and arms", Duration: 48 * time.Minute,
			ExerciseName: "Squat (Barbell)", Type: setlog.SetTypeWarmup, WeightKg: 20, Reps: 10,
		},
		{
			LocalStart: sampleStart, WorkoutName: "legs and arms", Duration: 48 * time.Minute,
			ExerciseName: "Squat (Barbell)", Type: setlog.SetTypeNormal, WeightKg: 50, Reps: 8,
		},
		{
			LocalStart: sampleStart, WorkoutName: "legs and arms", Duration: 48 * time.Minute,
			ExerciseName: "Elliptical Machine", Type: setlog.SetTypeNormal, DurationSec: 600,
		},
	}
}

type recordingStore struct {
	calls  int
	events []setlog.Event
}

func (s *recordingStore) AppendEvents(_ context.Context, events []setlog.Event) (setlog.AppendResult, error) {
	s.calls++
	s.events = append(s.events, events...)

	return setlog.AppendResult{Inserted: len(events)}, nil
}

func (s *recordingStore) EventsAfter(context.Context, int64, int) ([]setlog.Event, error) {
	return nil, nil
}

func newStrongImportService(store *recordingStore) *StrongImportService {
	log := biz.NewEventLog(store, DecodePayload)

	return NewStrongImportService(biz.NewStrongImport(log, EncodePayload))
}

func TestDecodeStrongCSV(t *testing.T) {
	h, err := decodeStrongCSV([]byte(strongSample))

	require.NoError(t, err)
	require.Equal(t, setlog.History{Rows: sampleRows()}, h)
}

func TestDecodeStrongCSVRestTimer(t *testing.T) {
	csv := strongHeader +
		`2026-08-24 06:24:50,"legs and arms ",48m,"Squat (Barbell)",W,20.0,10.0,0,0.0,
2026-08-24 06:24:50,"legs and arms ",48m,"Squat (Barbell) ",Rest Timer,0,0.0,0,60.0,
2026-08-24 06:24:50,"legs and arms ",48m,"Squat (Barbell)",1,50.0,8.0,0,0.0,
2026-08-24 06:24:50,"legs and arms ",48m,"Squat (Barbell)",Rest Timer,0,0.0,0,120.0,
2026-08-24 06:24:50,"legs and arms ",48m,"Elliptical Machine",1,0,0.0,0,600.0,
2026-08-24 06:24:50,"legs and arms ",48m,"Elliptical Machine",Rest Timer,0,0.0,0,0.0,
`

	h, err := decodeStrongCSV([]byte(csv))

	require.NoError(t, err)
	require.Equal(t, setlog.History{Rows: sampleRows(), Rests: []setlog.HistoryRest{
		{ExerciseName: "Squat (Barbell)", Sec: 60},
		{ExerciseName: "Squat (Barbell)", Sec: 120},
		{ExerciseName: "Elliptical Machine"},
	}}, h)
}

func TestDecodeStrongCSVByHeader(t *testing.T) {
	csv := "Reps,Notes,Set Order,Exercise Name,Extra,Workout Notes,Weight,Date,Duration,Workout Name,RPE,Seconds,Distance\n" +
		`10.0,slow,W,"Squat (Barbell)",x,tired,20.0,2026-08-24 06:24:50,48m,"legs and arms ",,0.0,0` + "\n" +
		`8.0,,1,"Squat (Barbell)",x,,50.0,2026-08-24 06:24:50,48m,"legs and arms ",,0.0,0` + "\n"
	want := sampleRows()[:2]
	want[0].Notes = "slow"
	want[0].WorkoutNotes = "tired"

	h, err := decodeStrongCSV([]byte(csv))

	require.NoError(t, err)
	require.Equal(t, setlog.History{Rows: want}, h)
}

func TestParseStrongDuration(t *testing.T) {
	for cell, want := range map[string]time.Duration{
		"48m":      48 * time.Minute,
		"1h 4m":    time.Hour + 4*time.Minute,
		"1h 50m":   time.Hour + 50*time.Minute,
		"1h":       time.Hour,
		"45s":      45 * time.Second,
		"2h 3m 4s": 2*time.Hour + 3*time.Minute + 4*time.Second,
	} {
		got, err := parseStrongDuration(cell)
		require.NoError(t, err, cell)
		require.Equal(t, want, got, cell)
	}

	for _, cell := range []string{"", " ", "abc", "48", "1.5h", "4m 1h", "2562048h"} {
		_, err := parseStrongDuration(cell)
		require.Error(t, err, cell)
	}
}

func TestParseSetOrder(t *testing.T) {
	for cell, want := range map[string]setlog.SetType{
		"W":  setlog.SetTypeWarmup,
		"D":  setlog.SetTypeDrop,
		"F":  setlog.SetTypeFailure,
		"1":  setlog.SetTypeNormal,
		"12": setlog.SetTypeNormal,
	} {
		got, err := parseSetOrder(cell)
		require.NoError(t, err, cell)
		require.Equal(t, want, got, cell)
	}

	for _, cell := range []string{"X", "w", "", "1.0"} {
		_, err := parseSetOrder(cell)
		require.ErrorContains(t, err, "is neither a set number nor W, D or F", cell)
	}
}

func TestDecodeStrongCSVRejects(t *testing.T) {
	cases := []struct {
		name string
		csv  string
		want string
	}{
		{
			"missing required column",
			"Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Distance,Seconds,RPE\n" +
				"2026-08-24 06:24:50,legs,48m,Squat,1,50.0,0,0.0,\n",
			"strong csv: no Reps column",
		},
		{
			"unknown set order",
			strongHeader + strongGoodRow + "2026-08-24 06:24:50,legs,48m,Squat,X,50.0,8.0,0,0.0,\n",
			`strong csv: line 3: Set Order: "X" is neither`,
		},
		{
			"rest timer in another case",
			strongHeader + "2026-08-24 06:24:50,legs,48m,Squat,rest timer,0,0.0,0,60.0,\n",
			`line 2: Set Order: "rest timer" is neither`,
		},
		{"rest timer junk", strongHeader + "2026-08-24 06:24:50,legs,48m,Squat,Rest Timer,0,0.0,0,soon,\n", "line 2: Seconds:"},
		{"rest timer without exercise", strongHeader + "2026-08-24 06:24:50,legs,48m,,Rest Timer,0,0.0,0,60.0,\n", "line 2: Exercise Name: empty"},
		{"fractional reps", strongHeader + "2026-08-24 06:24:50,legs,48m,Squat,1,50.0,7.5,0,0.0,\n", "line 2: Reps:"},
		{"weight NaN", strongHeader + "2026-08-24 06:24:50,legs,48m,Squat,1,NaN,8.0,0,0.0,\n", "line 2: Weight:"},
		{"rpe Inf", strongHeader + "2026-08-24 06:24:50,legs,48m,Squat,1,50.0,8.0,0,0.0,Inf\n", "line 2: RPE:"},
		{"reps beyond int32", strongHeader + "2026-08-24 06:24:50,legs,48m,Squat,1,50.0,1e10,0,0.0,\n", "line 2: Reps:"},
		{"date with a zone marker", strongHeader + "2026-08-24T06:24:50,legs,48m,Squat,1,50.0,8.0,0,0.0,\n", "line 2: Date:"},
		{"duration junk", strongHeader + "2026-08-24 06:24:50,legs,soon,Squat,1,50.0,8.0,0,0.0,\n", "line 2: Duration:"},
		{"blank exercise name", strongHeader + "2026-08-24 06:24:50,legs,48m,\"  \",1,50.0,8.0,0,0.0,\n", "line 2: Exercise Name: empty"},
		{"nine fields", strongHeader + "2026-08-24 06:24:50,legs,48m,Squat,1,50.0,8.0,0,0.0\n", "record on line 2: wrong number of fields"},
		{"empty input", "", "strong csv: empty file"},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			_, err := decodeStrongCSV([]byte(tc.csv))

			require.ErrorContains(t, err, tc.want)
		})
	}
}

func TestStrongImportServiceReport(t *testing.T) {
	store := &recordingStore{}
	var out bytes.Buffer
	opts := setlog.ImportOptions{Location: time.UTC, TemplatesFromHistory: true}

	err := newStrongImportService(store).Import(context.Background(), strings.NewReader(strongSample), opts, &out)

	require.NoError(t, err)
	sum := sha256.Sum256([]byte(strongSample))
	require.Len(t, store.events, 9)
	for _, e := range store.events {
		require.Equal(t, "import:strong:"+hex.EncodeToString(sum[:]), e.DeviceID)
	}
	require.Equal(t, "events: 9 (9 new, 0 skipped)\n"+
		"workouts: 1\n"+
		"sets: 3\n"+
		"templates: 1\n"+
		"exercises: 2\n"+
		"Squat (Barbell)\tWEIGHT_REPS\n"+
		"Elliptical Machine\tDURATION\n", out.String())
}

func TestStrongImportServiceParseErrorWritesNothing(t *testing.T) {
	store := &recordingStore{}
	var out bytes.Buffer
	csv := strongHeader + strongGoodRow + "2026-08-24 06:24:50,legs,48m,Squat,X,50.0,8.0,0,0.0,\n"

	err := newStrongImportService(store).Import(context.Background(), strings.NewReader(csv),
		setlog.ImportOptions{Location: time.UTC}, &out)

	require.ErrorContains(t, err, "line 3: Set Order")
	require.Zero(t, store.calls)
	require.Empty(t, out.String())
}
