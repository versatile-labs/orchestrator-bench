# orchestrator-bench

Side-by-side benchmarks of test orchestrators on GitHub Actions: the same suite, the same runner
image, the same job layout, run by the plain test runner and by each orchestrator. Every number this
repository shows comes from a workflow run you can open; a number without a run link is not a result.

Each comparison also proves that the orchestrator ran the same tests as the plain runner, with the
same outcome for each test. A run that drops, doubles or changes a test fails its workflow.

## What is compared

| Suite | Plain runner | Orchestrators | Corpus |
|---|---|---|---|
| Go (`go.yml`) | `go test ./...` | [vtc](https://github.com/versatile-sh/vtc) (built from `main` in the job) | [cobra](https://github.com/spf13/cobra) `v1.10.2`, [echo](https://github.com/labstack/echo) `v5.4.7`, and a generated module of 300 packages (`corpora/gen300`) |
| Playwright (`playwright.yml`) | `npx playwright test`, and `npx playwright test --shard=i/4` | vtc's Playwright split, [NSXBet/test-orchestrator](https://github.com/NSXBet/test-orchestrator) (`@nsxbet/playwright-orchestrator` 2.0.1, from npm) | A generated suite (`corpora/playwright`): 135 tests in 10 files against a local static app, with seeded, skewed durations, one `describe.serial` group, one serial file and one skipped test |
| Jest (`jest.yml`) | `npx jest` and `npx jest --shard=i/4` | vtc's Jest split | [mobx](https://github.com/mobxjs/mobx) at a pinned commit (MIT) |

The orchestrators are installed and run as their own documentation describes; no code of theirs is
copied here. Only the orchestrators' public commands are used.

## Large corpora

Real products' own suites, a few minutes long in one job, where the split matters most. Each is
cloned at a pinned commit (`corpora/<suite>/corpora.env`), installed and built as its own CI does,
and run through the same scripts, parity checks and baselines as the corpora above. None is in a
workflow's default `corpora`: name them to run them.

| Corpus | Suite | Product (owner, from its LICENSE or GitHub organisation) | Licence | Pinned commit | Changes made to run it with the plain runner |
|---|---|---|---|---|---|
| `prometheus` | Go | [Prometheus](https://github.com/prometheus/prometheus) (Prometheus Authors, a CNCF project) | Apache-2.0 | `646552db48a98789cc54f85709b3fa9aebbf1631` | None |
| `pebble` | Go | [Pebble](https://github.com/cockroachdb/pebble) (Cockroach Labs) | BSD-3-Clause | `a995e890c06ef86c583927906e16e7f313083a3f` | `internal/lint` removed: its test installs linters from the network |
| `react` | Jest | [React](https://github.com/react/react) (Meta) | MIT | `ec57b8ff4b6e9ae7f2de1f71968648c99b252130` | The `jest` key that blocks plain `jest` is removed from `package.json`; `jest.config.js` loads `scripts/jest/config.source.js` with `NODE_ENV=development` and `RELEASE_CHANNEL=stable`, the config of React's `yarn test -r=stable --env=development` |
| `reactnative` | Jest | [React Native](https://github.com/react/react-native) (Meta) | MIT | `656ddf6182fda72f4ce629972771b6399ed5b1b6` | None; the two codegen builds its CI runs before Jest |
| `sveltekit` | Playwright | [SvelteKit](https://github.com/sveltejs/kit) (the `sveltejs` organisation; LICENSE names its contributors) | MIT | `ae12ffa7c113a7ebd7b704c5b2dcba0b91fc45db` | The `basics` app's `test/playwright`, build mode, JS project only, renamed `chromium`, bundled Chromium instead of the Chrome channel, four workers as its CI, the app's `setup.js` as `globalSetup` (`corpora/playwright/shims/`) |
| `astro` | Playwright | [Astro](https://github.com/withastro/astro) (the `withastro` organisation; MIT, with MIT sections vendored from SvelteKit and Vite) | MIT | `46ac10f52e6665e3b9fb9319cc4a96c33b5e2172` | The `packages/astro` e2e suite; its one project renamed `chromium`, bundled Chromium instead of the Chrome channel |

The runners set `CI=true`, and these configs read it: SvelteKit and Astro retry a failed test twice
(a test that passes on a retry is `passed` for parity) and Astro runs one worker.

## Scenarios

| Scenario | Meaning |
|---|---|
| `warm` (Go) | Nothing changed since the previous run: go's test cache is primed by one unmeasured run of each tool, then each measured run replays it |
| `cold` (Go) | A fresh, empty `GOCACHE` before every run, and `-count=1`: everything compiles and every test runs |
| `ci-k4` | The suite split over four CI jobs. The plain baseline is a naive split (Go: every fourth package of `go list ./...`; Playwright and Jest: their own `--shard=i/4`). A tool with a planning step runs it in a plan job; one unmeasured full run first records the timings each timing-aware tool plans from |
| `one-machine` (Jest) | The whole suite in one job: `npx jest` against `shinsoku jest run` |
| Playwright `playwright (1 job)` | The whole suite in one job with plain `npx playwright test`; it is the reference of the parity checks |

vtc runs with its documented defaults, except that its split Go steps ask for four shards
(`corpora/go/shinsoku.yml`); the `ci-k4` step may cut a package by test (`tests: true`).

## How it is measured

- **Relógio (wall)**: from the start to the end of the command. For a sharded scenario, one
  repetition costs the slowest plan job plus the slowest shard job.
- **CPU**: user plus system time of the whole process tree, read from a dedicated cgroup v2
  (`cpu.stat` `usage_usec`) that the command runs in, so every child process counts. For a sharded
  scenario, the sum over every job of the repetition.
- **RAM**: the peak, sampled every 50 ms, of the RSS summed over every process of that cgroup (the
  PSS is kept in the JSON). For a sharded scenario, the largest job.
- **Repetitions**: interleaved: within a job the tools take turns and the order rotates each
  repetition. Results are medians; the raw value of every repetition is kept in the JSON. A
  published number and a new baseline use at least five repetitions; a routine vtc run uses three.
- **Same runner**: every tool of a scenario runs in the same job on the same VM, except across
  shards, where each shard is its own `ubuntu-24.04` job and all tools run in each.
- Installs, browser downloads, corpus checkout and `go mod download` happen before any measurement.

`bin/measure` falls back to `getrusage` and a `/proc` walk when the cgroup cannot be made; the JSON
names the method of every number (`method`).

## Parity

`bin/parity` reads the machine output of both sides (`go test -json`, Playwright's JSON reporter,
Jest's `--json`) and compares, test by test, the set of tests and the outcome of each. The orchestrated
side is the union of its shards. A test missing, extra, run twice or with another outcome is a `DIFF`
and fails the job. Go package results are merged across shards, since a package cut by test runs in
several.

A run that measures only vtc has no plain run of its own: it proves parity against the stored
reference of the plain run, `baselines/refs/<workflow>/*.ref.json` (for `go-changed`, the failing
tests of each change).

## Stored baselines

The plain runners and the other orchestrators do not change when vtc does, so they are measured once
and stored in `baselines/<workflow>.json`: per corpus, scenario and tool the medians (rep 0 excluded),
`n`, the runs they came from, the runner image and the versions they ran with (Go for the Go
workflows; Node, Jest or Playwright, and the other orchestrator for the JavaScript ones), and the
runner-speed calibration. `bin/baseline write` produces it from a run's artifacts.

Each workflow takes `tools`:

| `tools` | Measures | Then |
|---|---|---|
| `vtc` (default) | vtc only; the other tools' steps, and the Playwright `full` job, are skipped | The aggregate compares vtc with the stored baseline (`bin/baseline compare`) |
| `all` | Every tool, as before | The aggregate also uploads the artifact `baselines-<workflow>`: copy it into `baselines/` and commit, from a run on `main` only |

Every job that runs vtc first runs `tools/calibrate`, a fixed single-threaded loop of about one
second. The aggregate divides each job's wall and CPU time by that job's calibration over the
baseline's, so a slower runner does not read as a slower vtc. A baseline without a calibration (the
first one, seeded from runs that predate it) is compared without normalising, and says so.

The baseline is stale when this run's runner image or a version listed in `STALE_KEYS` of
`bin/baseline` differs from the one stored: the aggregate fails and names the difference. A corpus
with no stored baseline fails the same way. Both are fixed by a run with `tools=all`. The hosted
runner image changes about once a week, so expect to refresh the baseline that often.

## Reading the results

Each workflow uploads `results/<suite>.json` as the artifact `results-<suite>`: one entry per tool,
scenario and corpus with `wall_s`, `cpu_s`, `rss_mb`, `n`, `run_id`, `commit` (this repository) and
`corpus_commit`, the parity verdict and every repetition. The job summary of the `aggregate` job holds
one table per corpus and scenario, with rows Relógio, CPU and RAM and one column per tool.

Lower is better in every row. A difference smaller than the spread of the repetitions is noise.

## Results

No published run yet.

## Running it

The workflows run on `workflow_dispatch` and every Monday; nothing runs on a push except a lint.

```sh
gh workflow run go.yml -f vtc_ref=my-branch
gh workflow run playwright.yml
gh workflow run jest.yml -f tools=all -f reps=5 -f corpora='["realistic","mobx"]'
```

By default a run measures vtc only, three repetitions, on the `realistic` corpus of each workflow;
`corpora` adds the others (Go: `cobra`, `echo`, `gen300`, `prometheus`, `pebble`; Jest: `mobx`,
`react`, `reactnative`; Playwright: `nsx-basic`, `sveltekit`, `astro`). A large corpus has no stored
baseline until a `tools=all` run on `main`, with the five repetitions a baseline needs, seeds it:

```sh
gh workflow run go.yml -f tools=all -f reps=5 -f corpora='["prometheus","pebble"]'
gh workflow run jest.yml -f tools=all -f reps=5 -f corpora='["react","reactnative"]'
gh workflow run playwright.yml -f tools=all -f reps=5 -f corpora='["sveltekit","astro"]'
```

`vtc_ref` picks another vtc branch, tag or commit. Nothing here is meant to run on a laptop: the
measurement needs a runner with passwordless `sudo` for its cgroup.

## Licence

MIT, see [LICENSE](LICENSE). The corpora keep their own licences; they are fetched at run time and
never committed here, except the generated ones.
