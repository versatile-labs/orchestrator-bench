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

## Scenarios

| Scenario | Meaning |
|---|---|
| `warm` (Go) | Nothing changed since the previous run: go's test cache is primed by one unmeasured run of each tool, then each measured run replays it |
| `trusted` (Go) | Nothing changed, as `warm`, on a copy whose gate has earned trust (one pass, a shadow, one pass), so vtc may prove from go's cache that the run would only replay and skip `go test`; parity checks only that every reference failure fails. The job log lists the go processes one unchanged vtc run starts |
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
  PSS is kept in the JSON), never below the largest peak RSS of one process of the command, so a run
  shorter than one sample still reports its memory. For a sharded scenario, the largest job.
- **Repetitions**: at least five measured repetitions per tool, interleaved: within a job the tools
  take turns and the order rotates each repetition. Results are medians; the raw value of every
  repetition is kept in the JSON.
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
gh workflow run go.yml -f reps=5
gh workflow run playwright.yml
gh workflow run jest.yml
```

`vtc_ref` picks another vtc branch, tag or commit. Nothing here is meant to run on a laptop: the
measurement needs a runner with passwordless `sudo` for its cgroup.

## Licence

MIT, see [LICENSE](LICENSE). The corpora keep their own licences; they are fetched at run time and
never committed here, except the generated ones.
