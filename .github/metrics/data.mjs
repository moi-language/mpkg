// GitHub Actions adapter only. No dependencies in the package manager.
import assert from 'node:assert/strict'

export const moilRepository = 'moi-language/moil'

export function verifyRun(run, id, attempt, sha, preview = false) {
  assert((run.status === 'completed' || preview) && String(run.id) === id && String(run.run_attempt) === attempt &&
    run.head_sha === sha && run.head_repository.full_name === moilRepository &&
    run.path === '.github/workflows/native-c.yml' && ['push','release','workflow_run'].includes(run.event))
}

export function inventory(index, observedAt) {
  const names = new Set(), versions = new Set()
  const namePattern = /^[a-zA-Z_]\w*(?:\.[a-zA-Z_]\w*)*$/
  const semver = /^(?:0|[1-9]\d{0,3})(?:\.(?:0|[1-9]\d{0,3})){2}$/
  let files = 0
  for (const line of index.split(/\r?\n/)) {
    if (!line) continue
    const [name, version, symbols, hashes, ...deps] = line.split(/ +/)
    assert(name.length <= 128 && namePattern.test(name) && !/^(mois\.compiler|moilang\.library)(\.|$)/.test(name))
    assert(semver.test(version) && deps.length % 2 === 0)
    for (let i = 0; i < deps.length; i += 2)
      assert(namePattern.test(deps[i]) && semver.test(deps[i+1].replace(/^\^/, '')))
    const entries = symbols.split(','), digests = hashes.split(',')
    assert(entries.length <= 64 && entries.length === digests.length && new Set(entries).size === entries.length)
    assert(entries.every(s => /^[A-Za-z_]\w{0,95}$/.test(s)) && digests.every(h => /^[a-f0-9]{64}$/.test(h)))
    const key = name + '@' + version
    assert(!versions.has(key))
    versions.add(key)
    names.add(name)
    files += entries.length
  }
  return {sql: 'INSERT INTO registry_counts VALUES (?,?,?,?,?) ON CONFLICT(observed_at) DO NOTHING',
    params: [observedAt, names.size, versions.size, files, Buffer.byteLength(index)]}
}

const header = 'schema,version,revision,run_id,attempt,target,level,workload,qualification,status,pairs,checksum,moi_p50_us,moi_p95_us,moi_p99_us,c_p50_us,c_p95_us,c_p99_us,ratio_ppm,lower_ppm,upper_ppm,rss'
const checksums = {scalar:322638, array:809917188, audio:4211}

export function parseReport(csv, run, artifact) {
  const [first, ...lines] = csv.trimEnd().split('\n')
  assert(first === header && lines.length === 3)
  return lines.map((line, i) => {
    const values = line.split(',')
    assert.equal(values.length, 22)
    const row = Object.fromEntries(header.split(',').map((k,n) => [k, values[n]]))
    assert(row.schema === '1' && row.revision === run.head_sha && row.run_id === String(run.id) &&
      row.attempt === String(run.run_attempt) && row.qualification === 'exploratory' && row.rss === 'unmeasured')
    assert(row.version === (run.event === 'push' ? 'dev-' + run.head_sha : run.releaseTag))
    assert(['aarch64-apple-darwin','aarch64-unknown-linux-gnu','x86_64-unknown-linux-gnu'].includes(row.target))
    assert(/^-O[0123s]$/.test(row.level) && row.workload === Object.keys(checksums)[i])
    assert.equal(artifact, ['native-c',row.version,row.target,row.level.slice(1),row.run_id,row.attempt].join('-'))
    for (const key of header.split(',').slice(10,21)) {
      if (row.status === 'error') {
        assert.equal(row[key], '')
        row[key] = null
      } else {
        assert(/^\d{1,15}$/.test(row[key]))
        row[key] = Number(row[key])
      }
    }
    if (row.status !== 'error') {
      assert(row.pairs === 100 && row.checksum === checksums[row.workload] && row.lower_ppm <= row.upper_ppm)
      for (const lang of ['moi','c'])
        assert(row[lang+'_p50_us'] > 0 && row[lang+'_p50_us'] <= row[lang+'_p95_us'] && row[lang+'_p95_us'] <= row[lang+'_p99_us'])
      assert.equal(row.status, row.upper_ppm <= 1050000 ? 'pass' : row.lower_ppm > 1050000 ? 'miss' : 'inconclusive')
    }
    return row
  })
}

export function benchmark(run, rows) {
  assert(rows.length <= 45 && new Set(rows.map(r=>[r.target,r.level,r.workload].join('/'))).size === rows.length)
  return {sql: `INSERT INTO benchmark_runs VALUES (?,?,?,?,?,?,?,?)
    ON CONFLICT(run_id,attempt) DO UPDATE SET conclusion=excluded.conclusion, reports=excluded.reports
    WHERE benchmark_runs.conclusion='pending' AND benchmark_runs.revision=excluded.revision
      AND json_array_length(excluded.reports) >= json_array_length(benchmark_runs.reports)`,
    params: [run.id,run.run_attempt,run.head_sha,run.head_branch,run.event,run.created_at,run.conclusion,JSON.stringify(rows)]}
}
