package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"log/slog"
	"os"
	"time"

	"github.com/kdimtricp/setlog/server/internal/conf"
)

func main() {
	if len(os.Args) < 2 {
		usage()
	}

	verb := os.Args[1]
	cfg := conf.Load()

	var err error
	switch verb {
	case "migrate":
		err = migrate(context.Background(), cfg.Data)
	case "rebuild-projections":
		err = rebuildProjections(context.Background(), cfg.Data)
	case "import-strong":
		err = importStrong(context.Background(), cfg.Data, os.Args[2:], os.Stdout)
	case "verify":
		err = verify(context.Background(), cfg.Data, os.Args[2:], os.Stdout)
	case "stats":
		err = stats(context.Background(), cfg.Data, os.Args[2:], os.Stdout)
	case "export-csv":
		err = exportCSV(context.Background(), cfg.Data, os.Args[2:], os.Stdout)
	case "merge-exercise":
		var host string
		if host, err = os.Hostname(); err == nil {
			err = mergeExercise(context.Background(), cfg.Data, os.Args[2:], host, os.Stdout)
		}
	default:
		usage()
	}

	if err != nil {
		slog.Error("cli", "verb", verb, "err", err)
		os.Exit(1)
	}
}

func usage() {
	fmt.Fprintln(os.Stderr, "usage: cli <migrate|rebuild-projections|import-strong <csv> [--tz zone] [--templates-from-history]|verify [--tz zone]|stats|export-csv [--tz zone]|merge-exercise <from-id> <into-id>>")
	os.Exit(2)
}

func zoneOnly(verb string, args []string) (*time.Location, error) {
	fs := flag.NewFlagSet(verb, flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	tz := fs.String("tz", "Europe/Belgrade", "time zone of the printed dates")
	if err := fs.Parse(args); err != nil {
		return nil, fmt.Errorf("%s: %w", verb, err)
	}
	if fs.NArg() > 0 {
		return nil, errors.New(verb + ": takes no arguments besides --tz")
	}

	loc, err := time.LoadLocation(*tz)
	if err != nil {
		return nil, fmt.Errorf("%s: --tz: %w", verb, err)
	}

	return loc, nil
}
