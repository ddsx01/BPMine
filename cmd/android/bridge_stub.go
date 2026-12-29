//go:build !android

package main

import bpmineapp "bpmine/internal/app"

func getCore() *bpmineapp.App {
	return nil
}
