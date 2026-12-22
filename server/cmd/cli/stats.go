package main

import (
	"context"
	"errors"
	"fmt"
	"io"

	"github.com/kdimtricp/setlog/server/internal/conf"
	"github.com/kdimtricp/setlog/server/internal/data"
	"github.com/kdimtricp/setlog/server/internal/service"
)

func stats(ctx context.Context, cfg conf.Data, args []string, out io.Writer) error {
	if len(args) > 0 {
		return errors.New("stats: takes no arguments")
	}

	db, err := data.Open(cfg)
	if err != nil {
		return err
	}
	defer db.Close()

	if err := data.Migrate(ctx, db); err != nil {
		return fmt.Errorf("migrate %s: %w", cfg.SQLitePath, err)
	}

	if err := service.NewStatsService(data.NewSyncStatsStore(db)).WriteJSON(ctx, out); err != nil {
		return fmt.Errorf("stats: %w", err)
	}

	return nil
}
