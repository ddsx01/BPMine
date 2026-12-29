//go:build windows

package platform

// NewDefault returns the Windows platform media adapter.
func NewDefault() Adapter {
	return NoopAdapter{}
}
