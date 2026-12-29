package stream

import (
	"context"
	_ "embed"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"bpmine/internal/providers/innertube"
)

//go:embed ejs/yt.solver.lib.min.js
var ejsLibJS string

//go:embed ejs/yt.solver.core.min.js
var ejsCoreJS string

var (
	iframePlayerHashRe = regexp.MustCompile(`s\\/player\\/([0-9a-fA-F]+)\\/|s/player/([0-9a-fA-F]+)/`)
	stsRe              = regexp.MustCompile(`signatureTimestamp:(\d+)`)
)

// JSEvaluator executes JavaScript in a persistent global JS context (e.g., Android WebView V8).
type JSEvaluator func(name, code string) (string, error)

var (
	customJSEvalMu sync.RWMutex
	customJSEval   JSEvaluator
)

// SetJSEvaluator installs a platform-native persistent JS evaluator for CipherSolver.
func SetJSEvaluator(fn JSEvaluator) {
	customJSEvalMu.Lock()
	customJSEval = fn
	customJSEvalMu.Unlock()
}

type jsRuntime interface {
	Eval(name, code string) (string, error)
	Name() string
	Close()
}

type externalJSRuntime struct {
	fn JSEvaluator
}

func (r *externalJSRuntime) Eval(name, code string) (string, error) {
	return r.fn(name, code)
}

func (r *externalJSRuntime) Name() string { return "platform-native" }
func (r *externalJSRuntime) Close()       {}

type ensureCall struct {
	done chan struct{}
	sts  int
	err  error
}

// CipherSolver executes YouTube signature decipher & n-param transforms using
// embedded yt-dlp/ejs v0.9.0 inside a pure-Go wazero + QuickJS-NG WASM runtime
// (or a platform-native persistent JS evaluator when registered via SetJSEvaluator).
type CipherSolver struct {
	cacheDir string
	HTTP     *http.Client

	mu           sync.Mutex
	playerHash   string
	sts          int
	preprocessed string
	rt           jsRuntime

	ensureMu sync.Mutex
	ensure   *ensureCall
}

// NewCipherSolver creates a CipherSolver storing cached preprocessed player scripts under cacheDir.
func NewCipherSolver(cacheDir string) *CipherSolver {
	return &CipherSolver{
		cacheDir: cacheDir,
		HTTP:     &http.Client{Timeout: 60 * time.Second},
	}
}

// SetProxy updates the HTTP client used to fetch YouTube player base.js.
func (s *CipherSolver) SetProxy(proxyURL string) error {
	hc, err := innertube.NewHTTPClient(proxyURL, 60*time.Second)
	if err != nil {
		return err
	}
	s.mu.Lock()
	s.HTTP = hc
	s.mu.Unlock()
	return nil
}

func (s *CipherSolver) ensureRuntimeLocked() (jsRuntime, error) {
	if s.rt != nil {
		return s.rt, nil
	}
	customJSEvalMu.RLock()
	ext := customJSEval
	customJSEvalMu.RUnlock()

	var rt jsRuntime
	if ext != nil {
		rt = &externalJSRuntime{fn: ext}
	} else {
		var err error
		rt, err = newDefaultJSRuntime()
		if err != nil {
			return nil, err
		}
	}
	if _, err := rt.Eval("yt.solver.lib.min.js", "if (typeof structuredClone === 'undefined') globalThis.structuredClone = (x) => JSON.parse(JSON.stringify(x));\n"+ejsLibJS+"\nglobalThis.require = (m) => (lib.lib || lib)[m];"); err != nil {
		rt.Close()
		return nil, fmt.Errorf("eval ejs lib: %w", err)
	}
	if _, err := rt.Eval("yt.solver.core.min.js", ejsCoreJS); err != nil {
		rt.Close()
		return nil, fmt.Errorf("eval ejs core: %w", err)
	}
	s.rt = rt
	return rt, nil
}

// EnsurePlayer fetches and preprocesses the active YouTube player_es6 base.js (cached on disk),
// returning its signatureTimestamp (sts). The download and preprocessing run in a detached
// background singleflight so a caller's HTTP timeout cannot cancel them mid-flight.
func (s *CipherSolver) EnsurePlayer(ctx context.Context) (int, error) {
	s.mu.Lock()
	if s.preprocessed != "" && s.sts > 0 {
		sts := s.sts
		s.mu.Unlock()
		return sts, nil
	}
	s.mu.Unlock()

	s.ensureMu.Lock()
	call := s.ensure
	if call == nil {
		call = &ensureCall{done: make(chan struct{})}
		s.ensure = call
		go func(c *ensureCall) {
			bgCtx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
			defer cancel()
			sts, err := s.ensurePlayerBg(bgCtx)
			c.sts = sts
			c.err = err
			s.ensureMu.Lock()
			s.ensure = nil
			s.ensureMu.Unlock()
			close(c.done)
		}(call)
	}
	s.ensureMu.Unlock()

	select {
	case <-ctx.Done():
		return 0, ctx.Err()
	case <-call.done:
		return call.sts, call.err
	}
}

func (s *CipherSolver) ensurePlayerBg(ctx context.Context) (int, error) {
	s.mu.Lock()
	defer s.mu.Unlock()

	if s.preprocessed != "" && s.sts > 0 {
		return s.sts, nil
	}

	hash, err := s.fetchPlayerHashLocked(ctx)
	if err != nil {
		return 0, err
	}

	if pre, sts, ok := s.loadCachedPlayer(hash); ok {
		s.playerHash = hash
		s.sts = sts
		s.preprocessed = pre
		return sts, nil
	}

	baseURL := fmt.Sprintf("https://www.youtube.com/s/player/%s/player_es6.vflset/en_US/base.js", hash)
	slog.Info("downloading YouTube player base.js", "hash", hash)
	baseJS, err := s.httpGetStringLocked(ctx, baseURL)
	if err != nil {
		return 0, fmt.Errorf("fetch base.js: %w", err)
	}
	sts := 0
	if m := stsRe.FindStringSubmatch(baseJS); len(m) == 2 {
		sts, _ = strconv.Atoi(m[1])
	}

	rt, err := s.ensureRuntimeLocked()
	if err != nil {
		return 0, err
	}

	input := map[string]any{
		"type":                "player",
		"player":              baseJS,
		"output_preprocessed": true,
		"requests":            []any{},
	}
	inputJSON, err := json.Marshal(input)
	if err != nil {
		return 0, err
	}

	slog.Info("preprocessing YouTube player.js", "runtime", rt.Name(), "bytes", len(baseJS), "sts", sts)
	code := fmt.Sprintf("JSON.stringify(jsc.default(%s))", string(inputJSON))
	outStr, err := rt.Eval("preprocess.js", code)
	if err != nil {
		return 0, fmt.Errorf("ejs preprocess: %w", err)
	}

	var out struct {
		Type               string `json:"type"`
		Error              string `json:"error"`
		PreprocessedPlayer string `json:"preprocessed_player"`
	}
	if err := json.Unmarshal([]byte(outStr), &out); err != nil {
		return 0, fmt.Errorf("decode ejs preprocess output: %w", err)
	}
	if out.PreprocessedPlayer == "" {
		return 0, fmt.Errorf("ejs preprocess failed: %s", out.Error)
	}

	s.playerHash = hash
	s.sts = sts
	s.preprocessed = out.PreprocessedPlayer
	s.saveCachedPlayer(hash, sts, out.PreprocessedPlayer)
	slog.Info("cached preprocessed YouTube player.js", "hash", hash, "sts", sts, "bytes", len(out.PreprocessedPlayer))
	return sts, nil
}

type ejsRequest struct {
	Type       string   `json:"type"`
	Challenges []string `json:"challenges"`
}

// Solve evaluates signature (`sig`) and throttling (`n`) challenges using QuickJS-NG WASM.
func (s *CipherSolver) Solve(ctx context.Context, sigs, ns []string) (map[string]string, map[string]string, error) {
	if len(sigs) == 0 && len(ns) == 0 {
		return nil, nil, nil
	}
	if _, err := s.EnsurePlayer(ctx); err != nil {
		return nil, nil, err
	}

	s.mu.Lock()
	defer s.mu.Unlock()

	rt, err := s.ensureRuntimeLocked()
	if err != nil {
		return nil, nil, err
	}

	var reqs []ejsRequest
	if len(sigs) > 0 {
		reqs = append(reqs, ejsRequest{Type: "sig", Challenges: sigs})
	}
	if len(ns) > 0 {
		reqs = append(reqs, ejsRequest{Type: "n", Challenges: ns})
	}
	input := map[string]any{
		"type":                "preprocessed",
		"preprocessed_player": s.preprocessed,
		"requests":            reqs,
	}
	inputJSON, err := json.Marshal(input)
	if err != nil {
		return nil, nil, err
	}

	code := fmt.Sprintf("JSON.stringify(jsc.default(%s))", string(inputJSON))
	outStr, err := rt.Eval("solve.js", code)
	if err != nil {
		return nil, nil, fmt.Errorf("ejs solve: %w", err)
	}

	var out struct {
		Type      string `json:"type"`
		Responses []struct {
			Type  string            `json:"type"`
			Error string            `json:"error"`
			Data  map[string]string `json:"data"`
		} `json:"responses"`
	}
	if err := json.Unmarshal([]byte(outStr), &out); err != nil {
		return nil, nil, fmt.Errorf("decode ejs solve output: %w", err)
	}

	solvedSigs := map[string]string{}
	solvedNs := map[string]string{}
	idx := 0
	if len(sigs) > 0 && idx < len(out.Responses) {
		if out.Responses[idx].Type == "error" {
			return nil, nil, fmt.Errorf("ejs sig error: %s", out.Responses[idx].Error)
		}
		solvedSigs = out.Responses[idx].Data
		idx++
	}
	if len(ns) > 0 && idx < len(out.Responses) {
		if out.Responses[idx].Type == "error" {
			return nil, nil, fmt.Errorf("ejs n error: %s", out.Responses[idx].Error)
		}
		solvedNs = out.Responses[idx].Data
	}
	return solvedSigs, solvedNs, nil
}

// Decipher decodes a YouTube signatureCipher query string and transforms its `n` parameter.
func (s *CipherSolver) Decipher(ctx context.Context, signatureCipher string) (string, error) {
	vals, err := url.ParseQuery(signatureCipher)
	if err != nil {
		return "", err
	}
	rawURL := vals.Get("url")
	if rawURL == "" {
		return "", fmt.Errorf("signatureCipher missing url")
	}
	parsed, err := url.Parse(rawURL)
	if err != nil {
		return "", err
	}
	q := parsed.Query()

	var sigs, ns []string
	encSig := vals.Get("s")
	sp := vals.Get("sp")
	if sp == "" {
		sp = "sig"
	}
	if encSig != "" {
		sigs = []string{encSig}
	}
	nVal := q.Get("n")
	if nVal != "" {
		ns = []string{nVal}
	}

	if len(sigs) > 0 || len(ns) > 0 {
		solvedSigs, solvedNs, err := s.Solve(ctx, sigs, ns)
		if err != nil {
			return "", err
		}
		if encSig != "" {
			decSig, ok := solvedSigs[encSig]
			if !ok || decSig == "" {
				return "", fmt.Errorf("ejs returned empty sig")
			}
			q.Set(sp, decSig)
		}
		if nVal != "" {
			if decN, ok := solvedNs[nVal]; ok && decN != "" {
				q.Set("n", decN)
			}
		}
		parsed.RawQuery = q.Encode()
	}
	return parsed.String(), nil
}

// TransformURLNParam transforms the throttling `n` parameter in a YouTube stream URL if present.
func (s *CipherSolver) TransformURLNParam(ctx context.Context, rawURL string) (string, error) {
	parsed, err := url.Parse(rawURL)
	if err != nil {
		return rawURL, err
	}
	q := parsed.Query()
	nVal := q.Get("n")
	if nVal == "" {
		return rawURL, nil
	}
	_, solvedNs, err := s.Solve(ctx, nil, []string{nVal})
	if err != nil {
		return "", err
	}
	if decN, ok := solvedNs[nVal]; ok && decN != "" {
		q.Set("n", decN)
		parsed.RawQuery = q.Encode()
	}
	return parsed.String(), nil
}

func (s *CipherSolver) fetchPlayerHashLocked(ctx context.Context) (string, error) {
	body, err := s.httpGetStringLocked(ctx, "https://www.youtube.com/iframe_api")
	if err != nil {
		return "", fmt.Errorf("fetch iframe_api: %w", err)
	}
	m := iframePlayerHashRe.FindStringSubmatch(body)
	if len(m) >= 3 {
		if m[1] != "" {
			return m[1], nil
		}
		if m[2] != "" {
			return m[2], nil
		}
	}
	return "", fmt.Errorf("could not extract YouTube player hash from iframe_api")
}

func (s *CipherSolver) httpGetStringLocked(ctx context.Context, rawURL string) (string, error) {
	hc := s.HTTP
	if hc == nil {
		hc = &http.Client{Timeout: 60 * time.Second}
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, rawURL, nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("User-Agent", innertube.DesktopUserAgent)
	resp, err := hc.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("HTTP %d for %s", resp.StatusCode, rawURL)
	}
	b, err := io.ReadAll(resp.Body)
	if err != nil {
		return "", err
	}
	return string(b), nil
}

func (s *CipherSolver) loadCachedPlayer(hash string) (string, int, bool) {
	if s.cacheDir == "" {
		return "", 0, false
	}
	dir := filepath.Join(s.cacheDir, "playerjs")
	pre, err := os.ReadFile(filepath.Join(dir, hash+".preprocessed.js"))
	if err != nil || len(pre) == 0 {
		return "", 0, false
	}
	stsBytes, err := os.ReadFile(filepath.Join(dir, hash+".sts"))
	if err != nil {
		return "", 0, false
	}
	sts, err := strconv.Atoi(strings.TrimSpace(string(stsBytes)))
	if err != nil || sts <= 0 {
		return "", 0, false
	}
	return string(pre), sts, true
}

func (s *CipherSolver) saveCachedPlayer(hash string, sts int, preprocessed string) {
	if s.cacheDir == "" {
		return
	}
	dir := filepath.Join(s.cacheDir, "playerjs")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return
	}
	_ = os.WriteFile(filepath.Join(dir, hash+".preprocessed.js"), []byte(preprocessed), 0o644)
	_ = os.WriteFile(filepath.Join(dir, hash+".sts"), []byte(strconv.Itoa(sts)), 0o644)
}
