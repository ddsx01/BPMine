//go:build android

package stream

import (
	"context"
	"fmt"
)

func newDefaultJSRuntime() (jsRuntime, error) {
	return nil, fmt.Errorf("platform JS evaluator not registered on Android")
}

// EvalJS executes a self-contained JavaScript expression using the registered Android JS evaluator.
func EvalJS(ctx context.Context, code string) (string, error) {
	if ctx.Err() != nil {
		return "", ctx.Err()
	}
	customJSEvalMu.RLock()
	fn := customJSEval
	customJSEvalMu.RUnlock()
	if fn == nil {
		return "", fmt.Errorf("platform JS evaluator not registered on Android")
	}
	return fn("bpmine.js", code)
}
