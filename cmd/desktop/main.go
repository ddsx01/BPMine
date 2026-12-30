package main

import (
	"context"
	"log/slog"
	"os"

	bpmineapp "bpmine/internal/app"
	"bpmine/internal/audio"
	"bpmine/internal/audio/pure"
	"bpmine/internal/ui"

	gioapp "gioui.org/app"
	"gioui.org/unit"
)

func main() {
	var eng audio.Engine
	if pureEng, err := pure.NewEngine(); err == nil {
		eng = pureEng
	} else {
		slog.Warn("pure-Go audio engine unavailable, falling back to NoopEngine", "err", err)
		eng = audio.NewNoopEngine()
	}

	core, err := bpmineapp.New(context.Background(), bpmineapp.Options{
		Engine: eng,
	})
	if err != nil {
		slog.Error("failed to initialize BPMine", "err", err)
		os.Exit(1)
	}
	defer core.Close()

	go func() {
		w := new(gioapp.Window)
		w.Option(
			gioapp.Title("BPMine"),
			gioapp.Size(unit.Dp(1280), unit.Dp(860)),
		)
		if err := ui.NewShell(core).Run(w); err != nil {
			core.Logger.Error("window loop exited", "err", err)
			os.Exit(1)
		}
		os.Exit(0)
	}()
	gioapp.Main()
}
