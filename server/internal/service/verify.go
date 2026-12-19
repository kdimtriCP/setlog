package service

import (
	"context"
	"fmt"
	"io"
	"strings"
	"time"

	setlogv1 "github.com/kdimtricp/setlog/server/api/setlog/v1"
	"github.com/kdimtricp/setlog/server/internal/biz"
	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

type VerifyService struct {
	hist *biz.HistoryReader
}

func NewVerifyService(hist *biz.HistoryReader) *VerifyService {
	return &VerifyService{hist: hist}
}

func (s *VerifyService) Verify(ctx context.Context, loc *time.Location, out io.Writer) error {
	summary, err := s.hist.Summary(ctx)
	if err != nil {
		return err
	}

	return writeSummary(out, summary, loc)
}

func writeSummary(out io.Writer, s setlog.Summary, loc *time.Location) error {
	archived := 0
	for _, x := range s.Exercises {
		if x.Archived {
			archived++
		}
	}

	var b strings.Builder
	fmt.Fprintf(&b, "log: %d events\n", s.LogEvents)
	fmt.Fprintf(&b, "workouts: %d\n", s.Workouts)
	fmt.Fprintf(&b, "sets: %d\n", s.Sets)
	fmt.Fprintf(&b, "exercises: %d active, %d archived\n", len(s.Exercises)-archived, archived)
	for _, x := range s.Exercises {
		kind := strings.TrimPrefix(setlogv1.ExerciseKind(x.Kind).String(), "EXERCISE_KIND_")
		fmt.Fprintf(&b, "%s → %s · %s", x.Name, kind, x.ID)
		if x.Archived {
			b.WriteString(" · archived")
		}
		b.WriteString("\n")

		last, ok := s.LastSets[x.ID]
		if !ok {
			b.WriteString("    last —\n")
			continue
		}
		sets := make([]string, 0, len(last.Sets))
		for _, set := range last.Sets {
			sets = append(sets, formatSet(set))
		}
		fmt.Fprintf(&b, "    last %s · %s\n", last.WorkoutDate.In(loc).Format(time.DateTime), strings.Join(sets, ", "))
	}

	if _, err := io.WriteString(out, b.String()); err != nil {
		return fmt.Errorf("write summary: %w", err)
	}

	return nil
}

func formatSet(s setlog.Set) string {
	var parts []string
	if s.Type != setlog.SetTypeNormal && s.Type != setlog.SetTypeUnspecified {
		parts = append(parts, strongSetOrder(s.Type, 0))
	}

	var load string
	if s.WeightKg != 0 {
		load = fmt.Sprintf("%gkg", s.WeightKg)
	}
	if s.Reps != 0 {
		load += fmt.Sprintf("×%d", s.Reps)
	}
	if load != "" {
		parts = append(parts, load)
	}
	if s.DurationSec != 0 {
		parts = append(parts, fmt.Sprintf("%ds", s.DurationSec))
	}
	if s.DistanceM != 0 {
		parts = append(parts, fmt.Sprintf("%gm", s.DistanceM))
	}
	if s.RPE != 0 {
		parts = append(parts, fmt.Sprintf("@%g", s.RPE))
	}
	if len(parts) == 0 {
		return "0"
	}

	return strings.Join(parts, " ")
}
