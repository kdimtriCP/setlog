package main

import (
	"context"
	"fmt"
	"log/slog"

	"github.com/kdimtricp/setlog/server/internal/biz"
	"github.com/kdimtricp/setlog/server/internal/conf"
	"github.com/kdimtricp/setlog/server/internal/data"
	"github.com/kdimtricp/setlog/server/internal/service"
)

func rebuildProjections(ctx context.Context, cfg conf.Data) error {
	db, err := data.Open(cfg)
	if err != nil {
		return err
	}
	defer db.Close()

	if err := data.Migrate(ctx, db); err != nil {
		return fmt.Errorf("migrate %s: %w", cfg.SQLitePath, err)
	}

	n, err := biz.NewProjections(data.NewProjectionStore(db), service.DecodePayload).Rebuild(ctx)
	if err != nil {
		return fmt.Errorf("rebuild projections: %w", err)
	}

	slog.Info("rebuilt projections", "events", n)

	return nil
}
