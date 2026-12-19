package main

import (
	"context"
	"fmt"
	"io"

	"github.com/kdimtricp/setlog/server/internal/biz"
	"github.com/kdimtricp/setlog/server/internal/conf"
	"github.com/kdimtricp/setlog/server/internal/data"
	"github.com/kdimtricp/setlog/server/internal/service"
)

func exportCSV(ctx context.Context, cfg conf.Data, args []string, out io.Writer) error {
	loc, err := zoneOnly("export-csv", args)
	if err != nil {
		return err
	}

	db, err := data.Open(cfg)
	if err != nil {
		return err
	}
	defer db.Close()

	if err := data.Migrate(ctx, db); err != nil {
		return fmt.Errorf("migrate %s: %w", cfg.SQLitePath, err)
	}

	hist := biz.NewHistoryReader(data.NewHistoryStore(db))
	if err := service.NewStrongExportService(hist).Export(ctx, loc, out); err != nil {
		return fmt.Errorf("export-csv: %w", err)
	}

	return nil
}
