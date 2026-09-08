# Codestyle rules

- **NEVER use `time.Sleep` in tests** — use a channel with a timeout. Pattern: the mock
  sends into a buffered channel from `DoAndReturn`, the test does
  `select { case v := <-ch: ... case <-time.After(time.Second): require.Fail("timeout") }`.
- **Avoid `.AnyTimes()` in mock expectations.** It hides brittleness. Use exact counts
  (`Times(N)`) or explicit ranges. Only use it for noise-generating methods that are not
  the focus of the test.
- **No random values from a `fake` package in tests.** They collide, carry unexpected
  characters, and change with locale settings. Use explicit values: `Name: "source-class"`.
  If a value must be unique within one test, make that visible and deterministic:
  `fmt.Sprintf("source-class-%d", i)`.
- **Always `time.Now().UTC()`, never bare `time.Now()`.**
- Use `//go:build unit`, never the stale `// +build unit`.
- Do not add unit tests for trivial one-line functions where the test only duplicates the
  implementation and protects no behaviour.
- A new repository method gets an integration test against a real database, not a mock.
- Keep the API layer thin: decode, call one usecase, encode. Logic belongs in `internal/biz`.
- Minimal json tags — tag what crosses the wire, nothing else.
- Wrap errors through one designated helper package for the project (`internal/errs`),
  so a cause chain is never lost at a layer boundary.
- Prefer `require` over `assert`: a failed precondition should stop the test, not cascade.

## HTTP server timeouts

Kratos does **not** set them. `khttp.NewServer` builds its `&http.Server{}` with `Handler`
and `TLSConfig` only, so `ReadHeaderTimeout`, `ReadTimeout`, `WriteTimeout` and
`IdleTimeout` are all zero — no limit — unless `internal/server/http.go` assigns them.
`*khttp.Server` embeds `*http.Server`, which is why the assignments there are plain field
writes after construction. They are not decoration: deleting them turns the listener into
a Slowloris target and no test notices.

Those four plus `khttp.Timeout` (the per-request deadline, which kratos defaults to **1
second**) and `kratos.StopTimeout` are one policy, not six knobs. Defaults in this
harness: `readHeaderTimeout` 5s, `readTimeout` 15s, `writeTimeout` 10s, `idleTimeout` 60s,
`requestTimeout` 5s, `stopTimeout` 15s.

- **`writeTimeout` must stay below `stopTimeout`.** A request the server still considers
  legal when the stop budget runs out makes `Shutdown` return `context.DeadlineExceeded`,
  and Kubernetes or systemd then reads a clean shutdown as a failed termination.
- **`requestTimeout` must stay below `writeTimeout`**, and above whatever the database
  statement timeout is, so the slowest component is the one that gives up first and the
  error names the real cause.
- `writeTimeout` rules out SSE, long polling and slow large uploads: the response is cut
  at 10s. An endpoint needing one of those wants `writeTimeout` raised **and `stopTimeout`
  raised past it in the same change**, or that handler on its own server with its own
  timeouts.
