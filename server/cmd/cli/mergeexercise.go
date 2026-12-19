package main

import (
	"context"
	"errors"
	"fmt"
	"io"

	"github.com/kdimtricp/setlog/server/internal/biz"
	"github.com/kdimtricp/setlog/server/internal/conf"
	"github.com/kdimtricp/setlog/server/internal/data"
	"github.com/kdimtricp/setlog/server/internal/service"
)

func mergeExercise(ctx context.Context, cfg conf.Data, args []string, host string, out io.Writer) error {
	if len(args) != 2 {
		return errors.New("merge-exercise: want <from-id> <into-id>")
	}

	db, err := data.Open(cfg)
	if err != nil {
		return err
	}
	defer db.Close()

	if err := data.Migrate(ctx, db); err != nil {
		return fmt.Errorf("migrate %s: %w", cfg.SQLitePath, err)
	}

	log := biz.NewEventLog(data.NewEventStore(db), service.DecodePayload)
	merge := biz.NewExerciseMerge(log, data.NewHistoryStore(db), service.EncodePayload, "cli:"+host)
	r, err := merge.Merge(ctx, args[0], args[1])
	if err != nil {
		return fmt.Errorf("merge-exercise: %w", err)
	}

	archived := "already archived"
	if r.Archived {
		archived = "archived"
	}
	if _, err := fmt.Fprintf(out, "%s → %s: %d workout exercises moved, %s %s; events: %d (%d new)\n",
		r.From.Name, r.Into.Name, r.WorkoutExercises, r.From.Name, archived, r.Events, r.Inserted); err != nil {
		return fmt.Errorf("merge-exercise: %w", err)
	}

	return nil
}
