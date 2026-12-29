//go:build windows

package mpv

import (
	"os"
	"path/filepath"
	"testing"
)

func TestMpvSmokeIfPresent(t *testing.T) {
	dllPath := filepath.Join("..", "..", "..", ".local", "bin", "libmpv-2.dll")
	if _, err := os.Stat(dllPath); err != nil {
		t.Skip("libmpv-2.dll not downloaded; run just fetch-mpv")
	}
	cwd, _ := os.Getwd()
	_ = os.Chdir(filepath.Join("..", "..", ".."))
	defer func() { _ = os.Chdir(cwd) }()

	eng, err := NewEngine()
	if err != nil {
		t.Fatalf("NewEngine: %v", err)
	}
	if err := eng.SetVolume(0.75); err != nil {
		t.Fatalf("SetVolume: %v", err)
	}
	if err := eng.SetSpeed(1.0); err != nil {
		t.Fatalf("SetSpeed: %v", err)
	}
	if err := eng.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
}
