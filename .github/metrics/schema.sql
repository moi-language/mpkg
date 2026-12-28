CREATE TABLE IF NOT EXISTS registry_counts (
  observed_at TEXT PRIMARY KEY,
  packages INTEGER NOT NULL CHECK(packages >= 0),
  versions INTEGER NOT NULL CHECK(versions >= packages),
  files INTEGER NOT NULL CHECK(files >= versions),
  index_bytes INTEGER NOT NULL CHECK(index_bytes >= 0)
);

CREATE TABLE IF NOT EXISTS benchmark_runs (
  run_id INTEGER NOT NULL,
  attempt INTEGER NOT NULL,
  revision TEXT NOT NULL,
  ref TEXT NOT NULL,
  event TEXT NOT NULL,
  started_at TEXT NOT NULL,
  conclusion TEXT NOT NULL,
  reports TEXT NOT NULL CHECK(json_valid(reports) AND json_array_length(reports) BETWEEN 0 AND 45),
  PRIMARY KEY(run_id, attempt)
);

CREATE VIEW IF NOT EXISTS registry_daily AS
SELECT substr(observed_at,1,10) AS day, observed_at, packages, versions, files, index_bytes
FROM registry_counts WHERE observed_at IN (
  SELECT max(observed_at) FROM registry_counts GROUP BY substr(observed_at,1,10)
);

CREATE VIEW IF NOT EXISTS benchmark_dashboard AS
SELECT run_id, attempt, revision, ref, event, started_at, conclusion,
  json_extract(j.value,'$.version') AS version,
  json_extract(j.value,'$.target') AS target,
  json_extract(j.value,'$.level') AS level,
  json_extract(j.value,'$.workload') AS workload,
  json_extract(j.value,'$.status') AS status,
  json_extract(j.value,'$.pairs') AS pairs,
  json_extract(j.value,'$.checksum') AS checksum,
  json_extract(j.value,'$.moi_p50_us') AS moi_p50_us,
  json_extract(j.value,'$.moi_p95_us') AS moi_p95_us,
  json_extract(j.value,'$.moi_p99_us') AS moi_p99_us,
  json_extract(j.value,'$.c_p50_us') AS c_p50_us,
  json_extract(j.value,'$.c_p95_us') AS c_p95_us,
  json_extract(j.value,'$.c_p99_us') AS c_p99_us,
  json_extract(j.value,'$.ratio_ppm') / 1000000.0 AS moi_over_c,
  json_extract(j.value,'$.lower_ppm') / 1000000.0 AS lower_ratio,
  json_extract(j.value,'$.upper_ppm') / 1000000.0 AS upper_ratio
FROM benchmark_runs, json_each(reports) AS j;

CREATE VIEW IF NOT EXISTS benchmark_coverage AS
SELECT r.run_id, r.attempt, r.revision, r.ref, r.started_at, r.conclusion,
       count(d.workload) AS reported,
       45 - count(d.workload) AS missing,
       count(*) FILTER (WHERE d.status='pass') AS passed,
       count(*) FILTER (WHERE d.status='miss') AS missed,
       count(*) FILTER (WHERE d.status='inconclusive') AS inconclusive,
       count(*) FILTER (WHERE d.status='error') AS errors
FROM benchmark_runs r LEFT JOIN benchmark_dashboard d
  ON r.run_id=d.run_id AND r.attempt=d.attempt
GROUP BY r.run_id,r.attempt;
