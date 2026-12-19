package service

import (
	"context"
	"encoding/csv"
	"fmt"
	"io"
	"strconv"
	"strings"
	"time"

	"github.com/kdimtricp/setlog/server/internal/biz"
	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

var strongColumns = []string{
	"Date", "Workout Name", "Duration", "Exercise Name", "Set Order", "Weight", "Reps", "Distance", "Seconds", "RPE",
}

type StrongExportService struct {
	hist *biz.HistoryReader
}

func NewStrongExportService(hist *biz.HistoryReader) *StrongExportService {
	return &StrongExportService{hist: hist}
}

func (s *StrongExportService) Export(ctx context.Context, loc *time.Location, out io.Writer) error {
	rows, err := s.hist.ExportRows(ctx, loc)
	if err != nil {
		return err
	}

	return encodeStrongCSV(out, rows)
}

func encodeStrongCSV(out io.Writer, rows []setlog.HistoryRow) error {
	w := csv.NewWriter(out)
	if err := w.Write(strongColumns); err != nil {
		return fmt.Errorf("write strong csv: %w", err)
	}

	var (
		group  string
		number int
	)
	for _, r := range rows {
		if g := r.LocalStart.Format(time.DateTime) + "\x00" + r.WorkoutName + "\x00" + r.ExerciseName; g != group {
			group, number = g, 0
		}
		if r.Type == setlog.SetTypeNormal {
			number++
		}

		rpe := ""
		if r.RPE != 0 {
			rpe = formatStrongNumber(r.RPE)
		}
		if err := w.Write([]string{
			r.LocalStart.Format(time.DateTime),
			r.WorkoutName,
			formatStrongDuration(r.Duration),
			r.ExerciseName,
			strongSetOrder(r.Type, number),
			formatStrongNumber(r.WeightKg),
			formatStrongNumber(float64(r.Reps)),
			formatStrongNumber(r.DistanceM),
			formatStrongNumber(float64(r.DurationSec)),
			rpe,
		}); err != nil {
			return fmt.Errorf("write strong csv: %w", err)
		}
	}

	w.Flush()
	if err := w.Error(); err != nil {
		return fmt.Errorf("write strong csv: %w", err)
	}

	return nil
}

func strongSetOrder(t setlog.SetType, number int) string {
	switch t {
	case setlog.SetTypeWarmup:
		return "W"
	case setlog.SetTypeDrop:
		return "D"
	case setlog.SetTypeFailure:
		return "F"
	default:
		return strconv.Itoa(number)
	}
}

func formatStrongDuration(d time.Duration) string {
	minutes := max(int(d/time.Minute), 0)
	h, m := minutes/60, minutes%60
	switch {
	case h == 0:
		return fmt.Sprintf("%dm", m)
	case m == 0:
		return fmt.Sprintf("%dh", h)
	default:
		return fmt.Sprintf("%dh %dm", h, m)
	}
}

func formatStrongNumber(v float64) string {
	s := strconv.FormatFloat(v, 'f', -1, 64)
	if !strings.Contains(s, ".") {
		s += ".0"
	}

	return s
}
