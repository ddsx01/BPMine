package ui

import (
	"image"
	"math"
	"time"

	"gioui.org/f32"
	"gioui.org/io/event"
	"gioui.org/io/pointer"
	"gioui.org/layout"
	"gioui.org/op"
	"gioui.org/op/clip"
)

// CompassScreen identifies one of the 5 spatial screens around the Center hub.
type CompassScreen int

const (
	ScreenCenter CompassScreen = iota // (0, 0) Now Playing
	ScreenNorth                       // (0, -1) Queue & Playlists
	ScreenWest                        // (-1, 0) Library
	ScreenEast                        // (1, 0) Audio & Settings
	ScreenSouth                       // (0, 1) Search & Explorer
)

func (s CompassScreen) Coords() (float32, float32) {
	switch s {
	case ScreenNorth:
		return 0, -1
	case ScreenWest:
		return -1, 0
	case ScreenEast:
		return 1, 0
	case ScreenSouth:
		return 0, 1
	default:
		return 0, 0
	}
}

// compassCamera manages the 2D spatial compass position with spring physics.
type compassCamera struct {
	target CompassScreen
	posX   float32
	posY   float32
	velX   float32
	velY   float32

	// Drag state
	tag      byte
	dragging bool
	axis     int // 0=undecided, 1=horizontal, 2=vertical
	startPos f32.Point
	lastPos  f32.Point
	lastTime time.Time
	dragVX   float32
	dragVY   float32

	// Guard: when a drag starts on a child list that is not at its edge, disable that swipe axis.
	BlockNorthReturn bool
	BlockSouthReturn bool
}

func newCompassCamera() *compassCamera {
	return &compassCamera{target: ScreenCenter}
}

func (c *compassCamera) goTo(s CompassScreen) {
	c.target = s
	c.dragging = false
	c.axis = 0
}

// clampCrossArm enforces the "+" compass shape: you can move horizontally only near y=0,
// and vertically only near x=0.
func (c *compassCamera) clampCrossArm(x, y float32) (float32, float32) {
	if math.Abs(float64(y)) > 0.08 {
		x = 0
	}
	if math.Abs(float64(x)) > 0.08 {
		y = 0
	}
	if x < -1.05 {
		x = -1.05
	}
	if x > 1.05 {
		x = 1.05
	}
	if y < -1.05 {
		y = -1.05
	}
	if y > 1.05 {
		y = 1.05
	}
	return x, y
}

// step advances the critically damped spring physics toward target.
// Returns true if the camera is still animating and needs another frame.
func (c *compassCamera) step(dt float32) bool {
	if c.dragging {
		return true
	}
	if dt <= 0 {
		dt = 0.016
	}
	if dt > 0.05 {
		dt = 0.05
	}
	tx, ty := c.target.Coords()
	const stiffness = float32(220.0)
	const damping = float32(29.0) // ~critically damped for stiffness 220

	ax := stiffness*(tx-c.posX) - damping*c.velX
	ay := stiffness*(ty-c.posY) - damping*c.velY
	c.velX += ax * dt
	c.velY += ay * dt
	c.posX += c.velX * dt
	c.posY += c.velY * dt

	dx := float32(math.Abs(float64(tx - c.posX)))
	dy := float32(math.Abs(float64(ty - c.posY)))
	spd := float32(math.Abs(float64(c.velX)) + math.Abs(float64(c.velY)))
	if dx < 0.002 && dy < 0.002 && spd < 0.01 {
		c.posX, c.posY = tx, ty
		c.velX, c.velY = 0, 0
		return false
	}
	return true
}

// visibleScreens returns the screens that overlap the current viewport.
func (c *compassCamera) visibleScreens() []CompassScreen {
	all := []CompassScreen{ScreenCenter, ScreenNorth, ScreenWest, ScreenEast, ScreenSouth}
	out := make([]CompassScreen, 0, 2)
	for _, s := range all {
		sx, sy := s.Coords()
		if math.Abs(float64(sx-c.posX)) < 0.99 && math.Abs(float64(sy-c.posY)) < 0.99 {
			out = append(out, s)
		}
	}
	return out
}

// updateGesture attaches a topmost PassOp drag listener across area.
// Always call this AFTER rendering child widgets so Gio's back-to-front hitTest visits it first.
func (c *compassCamera) updateGesture(gtx layout.Context, area image.Rectangle, disabled bool) {
	if disabled || area.Dx() <= 0 || area.Dy() <= 0 {
		return
	}
	pass := pointer.PassOp{}.Push(gtx.Ops)
	cl := clip.Rect(area).Push(gtx.Ops)
	event.Op(gtx.Ops, &c.tag)

	w := float32(area.Dx())
	h := float32(area.Dy())
	tx, ty := c.target.Coords()

	for {
		ev, ok := gtx.Event(pointer.Filter{
			Target: &c.tag,
			Kinds:  pointer.Press | pointer.Drag | pointer.Release | pointer.Cancel,
		})
		if !ok {
			break
		}
		pe, ok := ev.(pointer.Event)
		if !ok {
			continue
		}
		switch pe.Kind {
		case pointer.Press:
			c.dragging = false
			c.axis = 0
			c.startPos = pe.Position
			c.lastPos = pe.Position
			c.lastTime = gtx.Now
			c.dragVX, c.dragVY = 0, 0

		case pointer.Drag:
			dx := pe.Position.X - c.startPos.X
			dy := pe.Position.Y - c.startPos.Y
			if c.axis == 0 {
				thresh := float32(gtx.Dp(20))
				if thresh < 14 {
					thresh = 14
				}
				if absF32(dx) > thresh || absF32(dy) > thresh {
					if absF32(dx) >= absF32(dy) {
						// Only allow horizontal compass pan from Center, West, or East
						if c.target == ScreenCenter ||
							(c.target == ScreenWest && dx < 0) ||
							(c.target == ScreenEast && dx > 0) {
							c.axis = 1
							c.dragging = true
						}
					} else {
						// Only allow vertical compass pan from Center, North, or South
						if c.target == ScreenCenter ||
							(c.target == ScreenNorth && dy < 0 && !c.BlockNorthReturn) ||
							(c.target == ScreenSouth && dy > 0 && !c.BlockSouthReturn) {
							c.axis = 2
							c.dragging = true
						}
					}
				}
			}
			if c.dragging {
				dt := float32(gtx.Now.Sub(c.lastTime).Seconds())
				if dt > 0.001 {
					c.dragVX = (pe.Position.X - c.lastPos.X) / (dt * w)
					c.dragVY = (pe.Position.Y - c.lastPos.Y) / (dt * h)
				}
				c.lastPos = pe.Position
				c.lastTime = gtx.Now

				nx, ny := tx, ty
				if c.axis == 1 {
					nx = tx - dx/w
					ny = 0
				} else if c.axis == 2 {
					if c.target == ScreenNorth && dy < 0 && c.BlockNorthReturn {
						c.dragging = false
						continue
					}
					if c.target == ScreenSouth && dy > 0 && c.BlockSouthReturn {
						c.dragging = false
						continue
					}
					ny = ty - dy/h
					nx = 0
				}
				c.posX, c.posY = c.clampCrossArm(nx, ny)
				gtx.Execute(op.InvalidateCmd{})
			}

		case pointer.Release, pointer.Cancel:
			if c.dragging {
				c.dragging = false
				if c.axis == 1 {
					proj := c.posX - c.dragVX*0.18
					switch c.target {
					case ScreenCenter:
						if proj < -0.25 {
							c.target = ScreenWest
						} else if proj > 0.25 {
							c.target = ScreenEast
						}
					case ScreenWest:
						if proj > -0.75 {
							c.target = ScreenCenter
						}
					case ScreenEast:
						if proj < 0.75 {
							c.target = ScreenCenter
						}
					}
				} else if c.axis == 2 {
					proj := c.posY - c.dragVY*0.18
					switch c.target {
					case ScreenCenter:
						if proj < -0.25 {
							c.target = ScreenNorth
						} else if proj > 0.25 {
							c.target = ScreenSouth
						}
					case ScreenNorth:
						if proj > -0.75 {
							c.target = ScreenCenter
						}
					case ScreenSouth:
						if proj < 0.75 {
							c.target = ScreenCenter
						}
					}
				}
				c.axis = 0
				gtx.Execute(op.InvalidateCmd{})
			}
		}
	}
	cl.Pop()
	pass.Pop()
}

func absF32(v float32) float32 {
	if v < 0 {
		return -v
	}
	return v
}
