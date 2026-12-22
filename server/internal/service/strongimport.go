package service

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/csv"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"math"
	"regexp"
	"strconv"
	"strings"
	"time"

	setlogv1 "github.com/kdimtricp/setlog/server/api/setlog/v1"
	"github.com/kdimtricp/setlog/server/internal/biz"
	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

const strongRestTimer = "Rest Timer"

var strongDuration = regexp.MustCompile(`^(?:(\d+)h)?\s*(?:(\d+)m)?\s*(?:(\d+)s)?$`)

var strongCells = []struct {
	column string
	decode func(row *setlog.HistoryRow, cell string) error
}{
	{"Date", func(row *setlog.HistoryRow, cell string) (err error) {
		row.LocalStart, err = time.Parse(time.DateTime, cell)
		return err
	}},
	{"Workout Name", func(row *setlog.HistoryRow, cell string) (err error) {
		row.WorkoutName, err = parseName(cell)
		return err
	}},
	{"Duration", func(row *setlog.HistoryRow, cell string) (err error) {
		row.Duration, err = parseStrongDuration(cell)
		return err
	}},
	{"Exercise Name", func(row *setlog.HistoryRow, cell string) (err error) {
		row.ExerciseName, err = parseName(cell)
		return err
	}},
	{"Set Order", func(row *setlog.HistoryRow, cell string) (err error) {
		if cell == strongRestTimer {
			return nil
		}
		row.Type, err = parseSetOrder(cell)
		return err
	}},
	{"Weight", func(row *setlog.HistoryRow, cell string) (err error) {
		row.WeightKg, err = parseAmount(cell)
		return err
	}},
	{"Reps", func(row *setlog.HistoryRow, cell string) (err error) {
		row.Reps, err = parseCount(cell)
		return err
	}},
	{"Distance", func(row *setlog.HistoryRow, cell string) (err error) {
		row.DistanceM, err = parseAmount(cell)
		return err
	}},
	{"Seconds", func(row *setlog.HistoryRow, cell string) (err error) {
		row.DurationSec, err = parseCount(cell)
		return err
	}},
	{"RPE", func(row *setlog.HistoryRow, cell string) (err error) {
		if cell == "" {
			return nil
		}
		row.RPE, err = parseAmount(cell)
		return err
	}},
}

type StrongImportService struct {
	imp *biz.StrongImport
}

func NewStrongImportService(imp *biz.StrongImport) *StrongImportService {
	return &StrongImportService{imp: imp}
}

func (s *StrongImportService) Import(ctx context.Context, in io.Reader, opts setlog.ImportOptions, out io.Writer) error {
	data, err := io.ReadAll(in)
	if err != nil {
		return fmt.Errorf("read strong csv: %w", err)
	}

	h, err := decodeStrongCSV(data)
	if err != nil {
		return err
	}

	sum := sha256.Sum256(data)
	h.SHA256 = hex.EncodeToString(sum[:])
	report, err := s.imp.Import(ctx, h, opts)
	if err != nil {
		return err
	}

	return writeReport(out, report)
}

func decodeStrongCSV(data []byte) (setlog.History, error) {
	r := csv.NewReader(bytes.NewReader(data))
	header, err := r.Read()
	if errors.Is(err, io.EOF) {
		return setlog.History{}, errors.New("strong csv: empty file")
	}
	if err != nil {
		return setlog.History{}, fmt.Errorf("strong csv: %w", err)
	}

	columns := map[string]int{}
	for i, name := range header {
		if _, ok := columns[name]; !ok {
			columns[name] = i
		}
	}
	for _, c := range strongCells {
		if _, ok := columns[c.column]; !ok {
			return setlog.History{}, fmt.Errorf("strong csv: no %s column", c.column)
		}
	}

	var h setlog.History
	for {
		record, err := r.Read()
		if errors.Is(err, io.EOF) {
			return h, nil
		}
		if err != nil {
			return setlog.History{}, fmt.Errorf("strong csv: %w", err)
		}

		row, err := decodeStrongRow(columns, record)
		if err != nil {
			line, _ := r.FieldPos(0)
			return setlog.History{}, fmt.Errorf("strong csv: line %d: %w", line, err)
		}
		if record[columns["Set Order"]] == strongRestTimer {
			h.Rests = append(h.Rests, setlog.HistoryRest{ExerciseName: row.ExerciseName, Sec: row.DurationSec})
			continue
		}
		h.Rows = append(h.Rows, row)
	}
}

func decodeStrongRow(columns map[string]int, record []string) (setlog.HistoryRow, error) {
	var row setlog.HistoryRow
	for _, c := range strongCells {
		if err := c.decode(&row, record[columns[c.column]]); err != nil {
			return setlog.HistoryRow{}, fmt.Errorf("%s: %w", c.column, err)
		}
	}
	if i, ok := columns["Notes"]; ok {
		row.Notes = record[i]
	}
	if i, ok := columns["Workout Notes"]; ok {
		row.WorkoutNotes = record[i]
	}

	return row, nil
}

func parseName(cell string) (string, error) {
	name := strings.TrimSpace(cell)
	if name == "" {
		return "", errors.New("empty")
	}

	return name, nil
}

func parseStrongDuration(cell string) (time.Duration, error) {
	m := strongDuration.FindStringSubmatch(cell)
	if m == nil {
		return 0, fmt.Errorf("%q is not like 1h 4m", cell)
	}

	var b strings.Builder
	for i, unit := range []string{"h", "m", "s"} {
		if m[i+1] != "" {
			b.WriteString(m[i+1] + unit)
		}
	}

	d, err := time.ParseDuration(b.String())
	if err != nil {
		return 0, fmt.Errorf("%q: %w", cell, err)
	}

	return d, nil
}

func parseSetOrder(cell string) (setlog.SetType, error) {
	switch cell {
	case "W":
		return setlog.SetTypeWarmup, nil
	case "D":
		return setlog.SetTypeDrop, nil
	case "F":
		return setlog.SetTypeFailure, nil
	}

	if _, err := strconv.Atoi(cell); err != nil {
		return setlog.SetTypeUnspecified, fmt.Errorf("%q is neither a set number nor W, D or F", cell)
	}

	return setlog.SetTypeNormal, nil
}

func parseAmount(cell string) (float64, error) {
	v, err := strconv.ParseFloat(cell, 64)
	if err != nil {
		return 0, err
	}
	if math.IsNaN(v) || math.IsInf(v, 0) {
		return 0, fmt.Errorf("%q is not a finite number", cell)
	}

	return v, nil
}

func parseCount(cell string) (int32, error) {
	v, err := parseAmount(cell)
	if err != nil {
		return 0, err
	}
	if v != math.Trunc(v) || v < math.MinInt32 || v > math.MaxInt32 {
		return 0, fmt.Errorf("%q is not a whole number in int32 range", cell)
	}

	return int32(v), nil
}

func writeReport(out io.Writer, r setlog.ImportReport) error {
	var b strings.Builder
	fmt.Fprintf(&b, "events: %d (%d new, %d skipped)\n", r.Events, r.Inserted, r.Events-r.Inserted)
	fmt.Fprintf(&b, "workouts: %d\n", r.Workouts)
	fmt.Fprintf(&b, "sets: %d\n", r.Sets)
	fmt.Fprintf(&b, "templates: %d\n", r.Templates)
	fmt.Fprintf(&b, "exercises: %d\n", len(r.Exercises))
	for _, x := range r.Exercises {
		kind := strings.TrimPrefix(setlogv1.ExerciseKind(x.Kind).String(), "EXERCISE_KIND_")
		fmt.Fprintf(&b, "%s\t%s\n", x.Name, kind)
	}

	if _, err := io.WriteString(out, b.String()); err != nil {
		return fmt.Errorf("write import report: %w", err)
	}

	return nil
}
