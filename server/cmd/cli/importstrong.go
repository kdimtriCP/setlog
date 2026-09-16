package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"time"

	"github.com/kdimtricp/setlog/server/internal/biz"
	"github.com/kdimtricp/setlog/server/internal/conf"
	"github.com/kdimtricp/setlog/server/internal/data"
	"github.com/kdimtricp/setlog/server/internal/model/setlog"
	"github.com/kdimtricp/setlog/server/internal/service"
)

func importStrong(ctx context.Context, cfg conf.Data, args []string, out io.Writer) error {
	fs := flag.NewFlagSet("import-strong", flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	tz := fs.String("tz", "Europe/Belgrade", "time zone of the Date column")
	fromHistory := fs.Bool("templates-from-history", false, "build a template from the latest workout of each name")
	if err := fs.Parse(args); err != nil {
		return fmt.Errorf("import-strong: %w", err)
	}
	path := fs.Arg(0)
	if err := fs.Parse(fs.Args()[min(1, fs.NArg()):]); err != nil {
		return fmt.Errorf("import-strong: %w", err)
	}
	if path == "" || fs.NArg() > 0 {
		return errors.New("import-strong: want exactly one csv path")
	}

	loc, err := time.LoadLocation(*tz)
	if err != nil {
		return fmt.Errorf("import-strong: --tz: %w", err)
	}
	f, err := os.Open(path)
	if err != nil {
		return fmt.Errorf("import-strong: %w", err)
	}
	defer f.Close()

	db, err := data.Open(cfg)
	if err != nil {
		return err
	}
	defer db.Close()

	if err := data.Migrate(ctx, db); err != nil {
		return fmt.Errorf("migrate %s: %w", cfg.SQLitePath, err)
	}

	log := biz.NewEventLog(data.NewEventStore(db), service.DecodePayload)
	imp := biz.NewStrongImport(log, service.EncodePayload)
	opts := setlog.ImportOptions{Location: loc, TemplatesFromHistory: *fromHistory}
	if err := service.NewStrongImportService(imp).Import(ctx, f, opts, out); err != nil {
		return fmt.Errorf("import %s: %w", path, err)
	}

	return nil
}
