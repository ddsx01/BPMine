package main

import (
	"bpmine/internal/ui"

	gioapp "gioui.org/app"
)

func main() {
	go func() {
		core := getCore()
		if core == nil {
			return
		}
		w := new(gioapp.Window)
		_ = ui.NewShell(core).Run(w)
	}()
	gioapp.Main()
}
