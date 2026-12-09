# orchestrator-bench

Side-by-side benchmarks of test orchestrators on GitHub Actions: the same suite, the same runner
image, the same job layout, run by the plain test runner and by each orchestrator. Every number this
repository shows comes from a workflow run you can open; a number without a run link is not a result.

Each comparison also proves that the orchestrator ran the same tests as the plain runner, with the
same outcome for each test. A run that drops, doubles or changes a test fails its workflow.

## What is compared

| Suite | Plain runner | Orchestrators | Corpus |
|---|---|---|---|
| Go (`go.yml`, `go-changed.yml`) | `go test ./...` | [vtc](https://github.com/versatile-sh/vtc) (built from `main` in the job, or the `vtc_ref` input) | `realistic` (generated, 200 packages), [cobra](https://github.com/spf13/cobra) `v1.10.2`, [echo](https://github.com/labstack/echo) `v5.4.7`, and `gen300` (generated, 300 packages, skewed) |
| Playwright (`playwright.yml`) | `npx playwright test`, and `npx playwright test --shard=i/k` | vtc's Playwright split, [NSXBet/test-orchestrator](https://github.com/NSXBet/test-orchestrator) (`@nsxbet/playwright-orchestrator` 2.0.1, from npm) | `realistic` (`corpora/playwright`, 135 tests in 10 files against a local static app, k=4), and `nsx-basic`: NSXBet's own `examples/basic`, cloned as-is at a pinned commit in the job (k=3; never copied here, it has no licence) |
| Playwright, one change (`playwright-changed.yml`) | `npx playwright test --only-changed=<base>`, in one job and with `--shard=i/4` | vtc's Playwright split with `plan --since <base>`, and the same other orchestrator over the `--only-changed` list | The same suite in a scratch repository: the base adds `tests/stamp.ts`, imported by two spec files; the change edits it and a third spec file, so it reaches three spec files |
| Playwright, same commit again (`playwright-cache.yml`) | `npx playwright test`, in one job and with `--shard=i/4` | vtc's Playwright split by whole files, with `test --cache` replaying from a result store the job filled once, and the same plan without the cache | The `playwright-changed` scratch repository at its change commit |
| Jest (`jest.yml`) | `npx jest` and `npx jest --shard=i/4` | vtc's Jest split, NSXBet's Jest orchestrator (`@nsxbet/jest-orchestrator` 0.2.1, from npm, run through its `discover`, `assign` and `run-shard` commands) | `realistic` (`corpora/jest-realistic`, 60 files), and [mobx](https://github.com/mobxjs/mobx) at a pinned commit (MIT) |
| Jest, one change (`jest-affected.yml`) | `npx jest`, and `npx jest --shard=i/4` | vtc `jest run --affected --base <base>` with its result store (a build without `--affected` runs the whole suite, labelled `vtc_affected=no`), and NSXBet's Jest orchestrator run per Nx project by `nx affected` with the Nx cache on | The realistic Jest corpus as an Nx workspace of five test projects (`bench/jest-affected-prep.sh`) |
| Playwright, one change (`playwright-affected.yml`) | `npx playwright test`, and `npx playwright test --shard=i/4` | vtc `playwright plan --since <base>` then `playwright test --cache`, and NSXBet's Playwright orchestrator run per Nx project by `nx affected` with the Nx cache on | The Playwright corpus as an Nx workspace of five spec projects (`bench/pw-affected-prep.sh`) |

### The `realistic` corpora

Each test lasts 20 ms, 100 ms, 1 s or 2 s, drawn from a seeded, skewed mix: most packages or files are
unit-like (70 % at 20 ms, 27 % at 100 ms, 3 % at 1 s), and 15 % are slow (20 / 30 / 35 / 15 %). Half of
each duration is CPU work (SHA-256 in a loop) and half is sleep, so the corpora neither hide nor
exaggerate the cost of parallel CPU use. The same mix drives the Go, Jest and Playwright corpora.

NSXBet's orchestrators have no affected mode of their own. In `jest-affected` and `playwright-affected` each Nx
project's `test`, `nsx-plan` and `nsx-shard` targets run them (`bench/nsx-jest-target.sh`, `bench/nsx-pw-target.sh`),
and `nx affected` (Nx `NX_VERSION`, exact, installed in the job) picks the projects a change reaches: the whole
project re-runs. Nx runs Playwright projects one at a time, since each starts the app on the same port.

The orchestrators are installed and run as their own documentation describes; no code of theirs is
copied here. Only the orchestrators' public commands are used.

## Real-product corpora (`realworld.yml`)

The corpora above are small or generated. These are real products of a few hundred test files or packages. They are
only run (never copied here: each is fetched at a pinned revision, `corpora/realworld/corpora.env`) and replayed
through their own history, the way a developer meets them: edit and rerun, pull, a pull request, a branch switch.

| Corpus | Suite | Product (owner) | Licence | Pinned base | Size | Why this one |
|---|---|---|---|---|---|---|
| `hugo` | Go | [Hugo](https://github.com/gohugoio/hugo) (the Hugo authors) | Apache-2.0 | `35997588c0f0` | 149 packages with tests (394 `_test.go` files) | Its CI runs `go test` headless on ubuntu with no service; a linear history of small changes; `CI` is unset for it, because with `CI` set its tests demand pandoc, asciidoctor and dart-sass |
| `prometheus` | Go | [Prometheus](https://github.com/prometheus/prometheus) (the Prometheus authors, CNCF) | Apache-2.0 | `b2a602494b65` | 94 packages with tests (301 files), several heavy (`tsdb`, `promql`) | A real company-shaped Go service whose CI runs the Go tests headless and offline; its merged pull requests are real merge and squash changes |
| `medusa` | Jest, and `turbo --affected` | [Medusa](https://github.com/medusajs/medusa) (MedusaJS) | MIT, except its Enterprise Edition files | `64532b8845c3` | 925 unit test files under `packages/*/src` (124 integration test files, which need a database, are excluded with `--testPathIgnorePatterns=/integration-tests/` on every root Jest arm; `yarn test` is `turbo run test`, and the root `jest.config.js` lists every package as a Jest project; turbo `^2.11`) | A real Yarn and Turborepo commerce monorepo; its CI shards the unit tests four ways on ubuntu, after one `yarn build` shared between jobs; the integration tests (database) are not run |
| `mattermost` | Jest | [Mattermost](https://github.com/mattermost/mattermost) `webapp/channels` (Mattermost) | Apache-2.0 (`webapp`) | `5bb4671a2610` | 1,371 test files (CI cuts the project into four shards, so one whole run is long) | A real product's web app whose own CI runs `npm run test-ci` headless on ubuntu with no service. Only the `webapp/` folder is replayed, so each step is exactly one real change to the web app |
| `lexical` | Playwright | [Lexical](https://github.com/facebook/lexical) playground (Meta) | MIT | `174953077ac1` | 78 spec files, rich-text mode, Chromium | An app that ships its own end-to-end suite and runs it against a local production build of the playground (`pnpm run prepare-ci`, then `playwright test --project=chromium` on port 4000, with `CI=true`), headless on ubuntu CI, with no backend or database. Its `edit-2`, `pull-10` and `pr` steps touch spec files, so the selection has something to reach |

Sizes come from the product's tree at the base, not from a run: the first run tells how long each takes.

Not picked, and why: Gitea, Consul and etcd (their tests need databases or multi-module setups the runner would have
to fake), n8n and the Vercel AI SDK (turbo monorepos, but their tests are Vitest, which vtc does not split, so there
would be no vtc arm), Strapi (Nx and per-package Jest configurations, no root project list), Backstage (its tests run
through its own `backstage-cli`, not plain Jest), tldraw (a real Playwright suite, but its CI needs a 32-core runner
and 20 minutes, so a 4-vCPU runner would not finish a repetition), and Mattermost's `mattermost-redux` project alone
(101 files: most steps would reach no test).

**ci-k4-pr.** A plan job per corpus fills vtc's caches with one run of the parent, then measures vtc's plan of the
change and uploads it with the timings; the four shard jobs take that plan, so the shards cut one plan, fill their own
caches the same way, and run their share. Go's plain arm runs every fourth package of `go list` with `-count=1`, as
vtc's gate does, so neither side replays cached results. Jest and Playwright's plain arms use their own selection with
`--shard`. The Playwright shards (`lexical`) each run one full-suite fill, and Lexical also rebuilds its playground after
every move: both are untested costs that may reach the 6-hour job limit, so run `lexical` with `devloop` alone first.
The other orchestrator the Jest and Playwright workflows measure is not in `realworld`: it needs per-project Nx targets
that these products do not have, and `jest-affected` and `playwright-affected` already cover it on a workspace built for it.

**vtc against turbo.** vtc has no workspace packages: it cannot run a turbo task graph. The `turbo --affected` arm
therefore runs on the one real turbo monorepo whose tests are Jest (`medusa`): `yarn turbo run test --affected` with
the task cache, against `shinsoku jest run --affected` over the same root project list. A second turbo corpus would
need vtc to split Vitest.

### What is replayed

Each product's history is taken from its own changes, one depth-1 snapshot each (`bin/rw-fetch`), and replayed as
a linear chain of bench changes that carry the real trees, so `--base`, `--changedSince`, `--only-changed` and
`--affected` all see a plain parent and child. The configuration vtc reads is ignored by git, so it never appears in a
change.

| Scenario | The change | Source in the history |
|---|---|---|
| `edit-1`, `edit-2`, `edit-3` | Three successive real changes, one rerun after each, the caches carried over | `E1` to `E3` of the corpus |
| `pull-10` | The next ten changes of the history at once | `TIP10`, the tenth after the base |
| `pr` | One merged change of 5 to 20 files, from its parent | `PRB` to `PRH` |
| `switch`, `switch-back` | A change ahead of the base with the same dependencies, then back | `SW` (6 to 25 changes ahead) |
| `ci-k4-pr` | The `pr` change over four jobs: the plain runner's own selection and split against vtc's plan and shard | `PRB` to `PRH`, with `-f scenarios=devloop+ci-k4` |

Notes on the sources: every step is one real change whose parent is the previous step (`edit-1` to `edit-3`, and the
`PRB` to `PRH` pair, were checked against the hosting API: the parent of each is the one before). Hugo and Lexical
push straight to the main branch, so their "pull request" is one change; Prometheus and Medusa squash or merge, so it
is one merged pull request; Prometheus follows its main line (first parent), so a merged pull request is one step.
Mattermost is replayed from its `webapp/` folder alone, and its steps are the successive changes that touch that
folder, so each step is that change's own web-app diff. No step changes a dependency file, except `pull-10` and
`switch` on Hugo (a `go.mod` update) and Lexical's `switch` (an `examples/` package file): a changed dependency file
triggers an unmeasured reinstall. Lexical's PR-sized change is older than the base (a 14-file change that edits
`Hashtags.spec.mjs`), so its parent is built from the lockfile of that older tree.

### The tools

| Suite | Plain arm | vtc arm |
|---|---|---|
| Go | `go test -json ./...`, its test cache restored from the run of the base | `shinsoku run changed --affected --base <parent> --force-selection` |
| Jest | `npx jest --changedSince=<parent>` (and the whole suite with `-f full=on`) | `shinsoku jest run --affected --base <parent>` |
| Jest, `medusa` only | `yarn turbo run test --affected` with `TURBO_SCM_BASE=<parent>` and its cache restored | the same vtc arm |
| Playwright | `npx playwright test --only-changed=<parent>` (and the whole suite with `-f full=on`) | `shinsoku playwright plan --since <parent>`, then `playwright test --cache` |

Every tool starts a series from the caches it saved after one unmeasured full run of the base (Go build and test
cache, Jest's transform cache, turbo's cache, vtc's result store). Installs, builds (Medusa's `yarn build`, Lexical's
`prepare-ci` after every move) and the checkout of each step are outside the measurement; only the rerun is measured.
Wall, CPU and peak memory come from the same cgroup as every other workflow, with at least three repetitions in an
order that rotates each repetition. Before any measurement the job stops if this vtc build lacks a flag a scenario
uses (`run --affected`, `plan --affected`, `jest run --affected`, `playwright plan --since`), so a usage error cannot
show up as a fast run; the job summary lists, for every step and tool, how many test runs the plain reference held and
how many the tool ran, so a step that selected nothing is visible. A parity DIFF, here "a test the plain runner reported failing that vtc (or turbo)
did not report failing", is recorded and warned about but does not fail the job unless `-f strict=on`: a real suite
has flaky tests.

Known limits, stated before the first run: vtc's Playwright selection follows what a spec file imports, so a change to
the playground's source reaches no spec unless a spec or a test utility changes; the corpus steps therefore include
spec changes, and both selecting tools may run few or no tests on a source-only step. Medusa's packages are not
rebuilt after a step (the `dist` of a dependency stays the one built at the base), the same for every tool. There is no
stored baseline for `realworld`: every run measures every tool.

## Scenarios

| Scenario | Meaning |
|---|---|
| `warm` (Go) | Nothing changed since the previous run: go's test cache is primed by one unmeasured run of each tool, then each measured run replays it |
| `cold` (Go) | A fresh, empty `GOCACHE` before every run, and `-count=1`: everything compiles and every test runs |
| `ci-k4` | The suite split over four CI jobs. The plain baseline is a naive split (Go: every fourth package of `go list ./...`; Playwright and Jest: their own `--shard=i/4`). A tool with a planning step runs it in a plan job; one unmeasured full run first records the timings each timing-aware tool plans from |
| `changed-cold` (Go) | One real commit (five per corpus, listed in `corpora/go/changes.txt`; the generated corpora edit one leaf and one core package) on top of its parent, fresh `GOCACHE`: `go test ./...` against `shinsoku run --affected --base <parent> --force-selection`. Each change is one repetition |
| `changed-warm` (Go) | The same, with `GOCACHE` restored from each tool's own run of the parent, as a CI cache would |
| `ci-k4-changed` (Go) | The same change over four CI jobs. `go test` starts from a fresh `GOCACHE`; with `tools=all`, `go test (setup-go cache)` starts from the build cache that a run of `go test ./...` on the base left, as `actions/setup-go` would restore it (its warm job is not counted, a previous CI run saved it; its restore is). vtc plans with `plan --affected` when its build offers it (an empty shard starts no `go test`), otherwise it skips a shard whose inputs hash the same as on the parent, and starts from the compiled dependencies that `action/deps-cache` restores (opt out with `deps_cache=off`) |
| `ci-k4-warm-cache` (Playwright) | Four CI jobs on a commit that already passed: each shard job runs vtc once with `--cache` to fill a store private to the job, then every measured `--cache` run replays from it. Parity holds the merged reports against the whole suite in one job; the summary lists how many files each run replayed |
| `ci-k4-changed` (Playwright) | Four CI jobs after one change: one unmeasured run of the base records the timings, then each tool plans and runs only the tests the change reaches. `--only-changed` in one job is the parity reference, and the plan job fails if it does not reach exactly the three spec files the change touches |
| `*-injected-failure` (Go) | One extra change that adds a failing test; every failure `go test` reports must also fail under vtc |
| `changed-cold`, `changed-warm` (Jest, Playwright) | One change since the base, in one job: the plain runner over the whole suite, NSXBet's orchestrator through `nx affected -t test`, and vtc's affected run with its result store. The change edits a source file three test files import, in two projects; `-fixture` edits a fixture two test files of one project import; `-injected-failure` adds a failing test file. `changed-cold` starts from a fresh runner; `changed-warm` restores vtc's result store, the Nx cache and (Jest) the transform cache from each tool's run of the base. Every failure of the plain runner must also fail under the other tools; the job fails unless vtc runs exactly the test files the change reaches and `nx affected` selects exactly those projects |
| `ci-k4-changed` (Jest, Playwright) | The same changes over four CI jobs, every cache restored from the base: the plain runner's own `--shard=i/4`, vtc's affected plan and shards with `--cache`, and NSXBet's per-project plans and shards through `nx affected -t nsx-plan` and `-t nsx-shard`. The same checks over the union of the shards |
| `cold`, `warm` (Jest) | The whole suite in one job, `npx jest` against `shinsoku jest run`; `cold` adds `--no-cache` |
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
side is the union of its shards, counted as a multiset (a Jest file run by two projects counts twice on
both sides). A test missing, extra or run more often is a `DIFF` and fails the job. A test that ran with
another outcome is `CHANGED`: shown in the table, never hidden. Go package results are merged across
shards, since a package cut by test runs in several. The `changed` scenarios select tests, so there the
check is that every failure of `go test ./...` also fails under vtc.

`Mais lento / ideal` (sharded Playwright) divides the slowest shard's test time by the ideal one,
`max(longest test, total / k)`; 1.00 is a perfect split.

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

Medians of five repetitions, `ubuntu-24.04` runners, 2026-12-08. Each cell is Relógio / CPU / RAM. A
run's job summary holds every table, including the single injected-failure case.

### Go, one commit changed ([run 48144620045](https://github.com/versatile-labs/orchestrator-bench/actions/runs/48144620045), vtc `main`)

| Corpus | Scenario | `go test ./...` | vtc |
|---|---|---:|---:|
| realistic | changed-cold | 64.7 s / 148.3 s / 405 MB | 34.4 s / 105.1 s / 743 MB |
| realistic | changed-warm | 3.2 s / 12.1 s / 334 MB | 3.7 s / 13.6 s / 648 MB |
| realistic | ci-k4-changed | 29.2 s / 255.5 s / 393 MB | 27.0 s / 256.4 s / 404 MB |
| gen300 | changed-cold | 44.5 s / 107.9 s / 396 MB | 34.4 s / 97.1 s / 705 MB |
| gen300 | changed-warm | 5.3 s / 19.7 s / 389 MB | 5.9 s / 21.8 s / 676 MB |
| gen300 | ci-k4-changed | 28.5 s / 218.8 s / 397 MB | 28.4 s / 221.0 s / 400 MB |
| cobra | changed-cold | 9.4 s / 31.4 s / 381 MB | 15.2 s / 54.4 s / 717 MB |
| cobra | changed-warm | 1.3 s / 3.2 s / 206 MB | 1.4 s / 3.6 s / 302 MB |
| cobra | ci-k4-changed | 9.0 s / 55.9 s / 373 MB | 9.2 s / 83.0 s / 406 MB |
| echo | changed-cold | 25.0 s / 83.0 s / 433 MB | 38.6 s / 136.4 s / 705 MB |
| echo | changed-warm | 3.8 s / 7.7 s / 371 MB | 4.0 s / 8.4 s / 422 MB |
| echo | ci-k4-changed | 18.6 s / 160.1 s / 396 MB | 24.5 s / 242.7 s / 406 MB |

Parity: SAME in every row; the injected failure fails under both tools in every corpus.

### Go, whole suite ([run 48124379439](https://github.com/versatile-labs/orchestrator-bench/actions/runs/48124379439), vtc `main`)

| Corpus | Scenario | `go test ./...` | vtc |
|---|---|---:|---:|
| realistic | cold | 65.4 s / 150.9 s / 406 MB | 46.4 s / 152.7 s / 728 MB |
| realistic | ci-k4 | 25.1 s | 24.5 s |
| gen300 | cold | 55.4 s / - / 388 MB | 57.4 s / - / 695 MB |
| gen300 | ci-k4 | 28.4 s | 28.2 s |
| cobra | ci-k4 | 11.0 s / 60.8 s | 8.7 s / 81.3 s |
| echo | ci-k4 | 18.5 s / 147 s | 19.0 s / 195 s |

### Playwright ([run 48124385634](https://github.com/versatile-labs/orchestrator-bench/actions/runs/48124385634))

| Corpus | | 1 job | `--shard` | vtc | NSXBet |
|---|---|---:|---:|---:|---:|
| realistic (k=4) | Relógio | 32.8 s | 23.4 s | 17.7 s | 12.2 s |
| | CPU | 25.4 s | 44.0 s | 55.3 s | 45.1 s |
| | RAM | 1875 MB | 1847 MB | 1841 MB | 1852 MB |
| | Mais lento / ideal | - | 1.82 | 1.23 | 1.18 |
| nsx-basic (k=3) | Relógio | 662.2 s | 511.6 s | 245.5 s | 228.0 s |
| | CPU | 3.1 s | 7.0 s | 17.0 s | 9.2 s |
| | RAM | 401 MB | 412 MB | 409 MB | 402 MB |
| | Mais lento / ideal | - | 2.32 | 1.09 | 1.02 |

Parity: SAME 5/5 for every tool.

### Jest ([run 48140649475](https://github.com/versatile-labs/orchestrator-bench/actions/runs/48140649475))

| Corpus | Scenario | `jest` / `jest --shard` | vtc | NSXBet |
|---|---|---:|---:|---:|
| realistic | ci-k4 | 6.0 s / 27.2 s / 681 MB | 6.4 s / 28.9 s / 688 MB | 7.0 s / 29.8 s / 698 MB |
| realistic | cold | 14.5 s / 24.0 s / 1340 MB | 14.6 s / 24.1 s / 1355 MB | |
| realistic | warm | 13.6 s / 22.9 s / 892 MB | 13.6 s / 22.9 s / 920 MB | |
| mobx | ci-k4 | 21.5 s / 111.5 s / 3069 MB | 21.3 s / 113.1 s / 2989 MB | 131.1 s / 152.2 s / 3812 MB |
| mobx | cold | 31.3 s / 80.3 s / 5343 MB | 31.4 s / 83.2 s / 5305 MB | |
| mobx | warm | 20.9 s / 38.3 s / 3509 MB | 21.0 s / 38.3 s / 3341 MB | |

Parity: SAME 5/5 everywhere except NSXBet on mobx, `CHANGED` 5/5 (40 tests that pass under `jest` fail).

## Running it

The workflows run on `workflow_dispatch` and every Monday; nothing runs on a push except a lint.

```sh
gh workflow run go.yml -f vtc_ref=my-branch
gh workflow run go-changed.yml -f vtc_ref=my-branch -f corpora='["realistic","cobra","echo","gen300"]'
gh workflow run playwright.yml
gh workflow run jest.yml -f tools=all -f reps=5 -f corpora='["realistic","mobx"]'
```

```sh
gh workflow run realworld.yml -f corpora='["hugo","prometheus"]'
gh workflow run realworld.yml -f corpora='["medusa","mattermost"]'
gh workflow run realworld.yml -f corpora='["lexical"]'
gh workflow run realworld.yml -f corpora='["hugo","prometheus","medusa","mattermost","lexical"]' -f scenarios=devloop+ci-k4
```

`realworld.yml` has its own inputs (`corpora`, `scenarios`, `full`, `strict`, `reps`, `vtc_ref`) and always measures
every tool.

By default a run measures vtc only, three repetitions, on the `realistic` corpus of each workflow;
`corpora` adds the others (Go: `cobra`, `echo`, `gen300`; Jest: `mobx`; Playwright: `nsx-basic`).
`vtc_ref` picks another vtc branch, tag or commit. On `go-changed.yml`, vtc's shards start from the
compiled dependencies by default: each shard restores `action/deps-cache` (taken from `vtc_ref`, so the
ref must contain it) by its key in one step, with restore-keys, so the GOCACHE of vtc starts from it
instead of empty. The shards use the action by remote ref, as a workflow does (a local path costs a quarter second of step-time resolution that a downloaded action pays at job set-up), so the ref in `go-changed.yml` and `vtc_ref` must name the same branch; the run fails otherwise. `-f deps_cache=off` is the opt-out: every shard compiles cold. No shard waits for a
deps job in the workflow under test, so the `Relógio` row of a vtc column is end to end as a CI run
pays it: the plan, plus the cache restore of the shards, plus the slowest shard. The `deps` job
(`cache_state=warm`) stands for the previous CI run that saved the cache: it runs first so the key
exists, its wall is shown in the `Job de deps (fora do caminho crítico)` row and never added.
`-f cache_state=miss` is the other case: every restore gets a key nobody saved (`miss-<run id>`), no
warm job runs, and go test and vtc both compile cold in their shards, so the table of a `miss` run
is the price of the first run of a key. Report `warm` and `miss` side by side; `-f local=off` skips the
single-machine `local` job when only `ci-k4-changed` matters. `bench/clock.sh` times the cache steps
from the first step after the bench checkout to the end of the cache step, with the busy CPU of the
whole machine over the same span, and charges them to every repetition.

With `-f tools=all` a `gowarm` job runs `go test ./...` on the base of the first change, in the folder
the shards use, and saves its build cache (and the module cache when `deps_cache=off`) keyed by the
runner, the Go version and `go.sum` (`go.mod` for a corpus without one), as `actions/setup-go` keys it.
The shards restore it and each repetition of `go test (setup-go cache)` starts from a fresh copy, so no
repetition sees the results of another. `go test` replays the results of passed tests whose inputs are
unchanged, as it does on a CI run with that cache. Its parity is checked as vtc's is. The cold `go test`
arm stays as it was.
`-f results_cache=on` makes the vtc arm like-for-like with it: the shards run vtc's `changed` gate (no
`-count=1`, so go replays the passed results it validates) and a `vtcwarm` job runs that gate on the base
and saves the build cache with vtc's `action/deps-cache/save`; each shard restores it with
`action/deps-cache` and its `results` input, in the same step as the dependencies. The default `ci-changed` gate runs `-count=1` and never reads the cache.
On `go.yml` and `go-changed.yml`, `-f profile=on` adds, after the
measured repetitions, one unmeasured run of each tool per warm case (`warm`, `changed-warm`) under `strace`,
with vtc's CPU and allocation profiles (`VTC_PPROF`) and its trace (`VTC_TRACE`, when the ref has it): the
local job's artifact holds them in `profile/<tool>-<corpus>-<case>/`, and the job summary lists every process
started, with its start and its life (`bin/spawns`). On `go.yml` and `go-changed.yml`, `-f vxtest_ref=<commit or
tag>` builds vxtest from versatile-sh/vxc at that ref (`bin/build-vxtest`) and puts it on `PATH` only for vtc's `warm`
and `changed-warm` runs (and vtc's parent run of each change), each with its own user cache: the `warm` runs keep one
across repetitions, as they keep their GOCACHE, and `changed-warm` starts from a copy of the parent run's, as its
GOCACHE does. vtc then runs its Go shards through vxtest; the env record carries `vxtest_sha`. Nothing here is meant to run on a laptop: the
measurement needs a runner with passwordless `sudo` for its cgroup.

## Licence

MIT, see [LICENSE](LICENSE). The corpora keep their own licences; they are fetched at run time and
never committed here, except the generated ones.
