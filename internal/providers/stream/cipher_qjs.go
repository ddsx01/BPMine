//go:build !android

package stream

import (
	"context"
	"fmt"

	"github.com/fastschema/qjs"
)

type qjsRuntime struct {
	rt *qjs.Runtime
}

func (r *qjsRuntime) Eval(name, code string) (string, error) {
	val, err := r.rt.Eval(name, qjs.Code(code))
	if err != nil {
		return "", err
	}
	defer val.Free()
	return val.String(), nil
}

func (r *qjsRuntime) Name() string { return "quickjs-ng-wasm" }
func (r *qjsRuntime) Close()       { r.rt.Close() }

func newDefaultJSRuntime() (jsRuntime, error) {
	q, err := qjs.New()
	if err != nil {
		return nil, fmt.Errorf("init quickjs-ng wasm: %w", err)
	}
	return &qjsRuntime{rt: q}, nil
}

// EvalJS executes a self-contained JavaScript expression inside a sandboxed QuickJS-NG WASM runtime.
func EvalJS(ctx context.Context, code string) (string, error) {
	if ctx.Err() != nil {
		return "", ctx.Err()
	}
	rt, err := qjs.New()
	if err != nil {
		return "", fmt.Errorf("init quickjs-ng wasm: %w", err)
	}
	defer rt.Close()

	val, err := rt.Eval("bpmine.js", qjs.Code(code))
	if err != nil {
		return "", fmt.Errorf("quickjs eval: %w", err)
	}
	defer val.Free()
	return val.String(), nil
}
