package ui

import (
	"math"
	"testing"
)

func TestCompassSpringConvergence(t *testing.T) {
	cam := newCompassCamera()
	cam.goTo(ScreenEast)
	for i := 0; i < 120; i++ {
		if !cam.step(0.016) {
			break
		}
	}
	if math.Abs(float64(cam.posX-1.0)) > 0.01 || math.Abs(float64(cam.posY)) > 0.01 {
		t.Fatalf("expected camera at (1,0), got (%v,%v)", cam.posX, cam.posY)
	}
}

func TestCompassCrossArmClamping(t *testing.T) {
	cam := newCompassCamera()
	x, y := cam.clampCrossArm(0.5, 0.5)
	if x != 0 && y != 0 {
		t.Fatalf("cross arm must clamp one axis to 0, got (%v,%v)", x, y)
	}
	x, _ = cam.clampCrossArm(-2.0, 0)
	if x != -1.05 {
		t.Fatalf("expected min clamp -1.05, got %v", x)
	}
}

func TestDistinctEventTagAddresses(t *testing.T) {
	u := &UI{}
	ptrs := make(map[*byte]string)
	add := func(p *byte, name string) {
		if prev, exists := ptrs[p]; exists {
			t.Fatalf("duplicate event tag address: %s and %s share %p", prev, name, p)
		}
		ptrs[p] = name
	}
	add(&u.volTag, "volTag")
	add(&u.speedTag, "speedTag")
	add(&u.volBarTag, "volBarTag")
	add(&u.seekTag, "seekTag")
	add(&u.keyTag, "keyTag")
	for i := range u.eqTags {
		add(&u.eqTags[i], "eqTag")
	}
}

func TestCompassVisibleScreens(t *testing.T) {
	cam := newCompassCamera()
	vis := cam.visibleScreens()
	if len(vis) != 1 || vis[0] != ScreenCenter {
		t.Fatalf("expected only center visible at (0,0), got %v", vis)
	}
	cam.posX = 0.5
	vis = cam.visibleScreens()
	if len(vis) != 2 {
		t.Fatalf("expected 2 screens visible mid-swipe to East, got %v", vis)
	}
}
