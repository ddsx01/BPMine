//go:build android

package authflow

import (
	"context"
	"errors"
	"sync"
)

type androidSignInResult struct {
	cookies string
	err     error
}

var (
	androidMu       sync.Mutex
	androidLauncher func()
	androidWaitCh   chan androidSignInResult
)

// RegisterAndroidLauncher registers the Kotlin callback that opens LoginActivity.
func RegisterAndroidLauncher(fn func()) {
	androidMu.Lock()
	androidLauncher = fn
	androidMu.Unlock()
}

// CompleteAndroidSignIn delivers cookies (or an error) from Android LoginActivity.
func CompleteAndroidSignIn(cookies string, err error) {
	androidMu.Lock()
	ch := androidWaitCh
	androidWaitCh = nil
	androidMu.Unlock()
	if ch != nil {
		ch <- androidSignInResult{cookies: cookies, err: err}
	}
}

// SignIn launches Android's native WebView LoginActivity and waits for session cookies.
func SignIn(ctx context.Context, _ string) (string, error) {
	androidMu.Lock()
	launch := androidLauncher
	if launch == nil {
		androidMu.Unlock()
		return "", errors.New("Android WebView login is not initialized")
	}
	ch := make(chan androidSignInResult, 1)
	androidWaitCh = ch
	androidMu.Unlock()

	launch()

	select {
	case <-ctx.Done():
		androidMu.Lock()
		androidWaitCh = nil
		androidMu.Unlock()
		return "", ctx.Err()
	case res := <-ch:
		return res.cookies, res.err
	}
}
