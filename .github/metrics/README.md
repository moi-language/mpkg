# Moil metrics ingestion

GitHub Actions glue only. The CLI never loads this code. Install schema.sql
once on the separate Cloudflare D1 database `moil-metrics`. Set mpkg Actions
variables `MOIL_METRICS_ACCOUNT_ID`, `MOIL_METRICS_DATABASE_ID`, and secret
`MOIL_METRICS_D1_TOKEN` with D1 edit permission for that Cloudflare account.
If the built-in token cannot read public Moil artifacts, configure
`MOIL_METRICS_READ_TOKEN` with Actions read on moi-language/moil.
The sender uses `MPKG_DISPATCH_TOKEN` in moi-language/moil with Contents write
on moi-language/mpkg only. Both workflows must land on the default branches.

The `moil-metrics-v1` repository event supplies run_id, attempt and revision.
Manual replay accepts the same coordinates. Only completed Moil push and
release measurements are accepted. Missing reports are visible via
`json_array_length(reports) < 45` in benchmark_runs and fail ingestion after
recording the partial run. A repeated delivery keeps the first observation
for the run and attempt. Rerun all upstream jobs for a new attempt. Raw samples
expire with GitHub artifacts. Dashboard results are exploratory.

Registry observations run daily, on delivery and manually (leave run ID
blank). The public index counts unique package names, releases and file
entries across releases. No identities, package sources or credentials are
stored. Failed requests leave a gap. UTC dates use the last successful
observation for each day.

```sql
SELECT * FROM registry_daily ORDER BY day DESC LIMIT 30;
SELECT * FROM benchmark_coverage ORDER BY started_at DESC LIMIT 30;
SELECT started_at, revision, version, target, level, workload, status,
       moi_p50_us, moi_p95_us, moi_p99_us, c_p50_us, moi_over_c
FROM benchmark_dashboard ORDER BY started_at DESC LIMIT 90;
```

Run `node .github/metrics/test.mjs` on Node 22.13+ for offline checks.
Use `node .github/metrics/collect.mjs registry --preview` for a read-only
inventory and `RUN_ID=... ATTEMPT=1 REVISION=... node .github/metrics/collect.mjs --preview`
with GitHub read access for artifact validation. Local preview uses the
authenticated GitHub CLI when GH_TOKEN is unset. It prints the parameterized
request to stdout and never sends that request to D1. Preview can inspect
an unfinished run. Such snapshots carry the conclusion `pending` and exit
unsuccessfully for incomplete coverage. A completed delivery can replace a
pending snapshot of the same revision without losing observations.
