import {execFileSync} from 'node:child_process'
import {mkdtempSync,writeFileSync,unlinkSync,rmdirSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {createHash} from 'node:crypto'
import assert from 'node:assert/strict'
import {inventory, benchmark, parseReport} from './data.mjs'

const env = process.env
function read(url, token, limit = 1048576) {
  const api = 'https://api.github.com/'
  if (!token && process.argv[2] === '--preview' && url.startsWith(api)) {
    return execFileSync('gh',['api',url.slice(api.length)],{maxBuffer:limit,timeout:45000})
  }
  const args = ['-fsSL','--proto','=https','--max-time','45','--max-filesize',String(limit)]
  if (token) args.push('-H','@-')
  const input = token ? 'Authorization: Bearer ' + token + '\n' : ''
  return execFileSync('curl',[...args,url],{input,maxBuffer:limit,env:{PATH:env.PATH}})
}
function github(path) {
  return JSON.parse(read('https://api.github.com/repos/moislang/moil/' + path,env.GH_TOKEN))
}
function member(zip, name) {
  const dir = mkdtempSync(tmpdir() + '/metrics-')
  const file = dir + '/report.zip'
  writeFileSync(file,zip)
  try {
    return execFileSync('unzip',['-p',file,name],{maxBuffer:65536,timeout:5000,env:{PATH:env.PATH}})
  } finally {
    unlinkSync(file)
    rmdirSync(dir)
  }
}
async function persist(payload) {
  assert(/^[0-9a-f]{32}$/.test(env.ACCOUNT) && /^[0-9a-f-]{36}$/.test(env.DATABASE) && env.D1_TOKEN)
  const response = await fetch('https://api.cloudflare.com/client/v4/accounts/' + env.ACCOUNT +
    '/d1/database/' + env.DATABASE + '/query', {
      method:'POST', redirect:'error', signal:AbortSignal.timeout(30000),
      headers:{Authorization:'Bearer ' + env.D1_TOKEN,'Content-Type':'application/json'},
      body:JSON.stringify(payload)
    })
  const data = await response.json()
  assert(response.ok && data.success && data.result[0].success, 'D1 write failed, HTTP ' + response.status)
}

if (process.argv[2] === 'registry') {
  const payload = inventory(read('https://mpkg.aggitech.com/v1/index', null, 16777216).toString(),new Date().toISOString())
  if (process.argv[3] === '--preview') console.log(JSON.stringify(payload))
  else await persist(payload)
} else {
  const {RUN_ID:id, ATTEMPT:attempt, REVISION:sha} = env
  assert(/^[1-9]\d{0,14}$/.test(id) && /^[1-9]\d{0,5}$/.test(attempt) && /^[a-f0-9]{40}$/.test(sha))
  const path = 'actions/runs/' + id
  const run = github(path + '/attempts/' + attempt)
  const preview = process.argv[2] === '--preview'
  assert((run.status === 'completed' || preview) && String(run.id) === id && String(run.run_attempt) === attempt &&
    run.head_sha === sha && run.head_repository.full_name === 'moislang/moil' &&
    run.path === '.github/workflows/native-c.yml' && ['push','release','workflow_run'].includes(run.event))
  const artifacts = github(path + '/artifacts?per_page=100')
  assert(artifacts.total_count <= 100)
  const rows = []
  for (const item of artifacts.artifacts) {
    if (!item.name.startsWith('native-c-') || !item.name.endsWith('-' + id + '-' + attempt)) continue
    assert(!item.expired && item.size_in_bytes <= 8388608 && Number.isSafeInteger(item.id))
    if (run.event !== 'push' && !run.releaseTag) {
      const tag = /^native-c-(v\d+\.\d+\.\d+(?:-[\w.-]+)?)-(?:aarch64|x86_64)-/.exec(item.name)?.[1]
      assert(tag && github('releases/tags/' + tag).published_at && github('commits/' + tag).sha === sha)
      run.releaseTag = tag
    }
    const zip = read('https://api.github.com/repos/moislang/moil/actions/artifacts/' + item.id + '/zip',env.GH_TOKEN,8388608)
    assert.equal('sha256:' + createHash('sha256').update(zip).digest('hex'),item.digest)
    const csv = member(zip,'analytics.csv')
    const expected = createHash('sha256').update(csv).digest('hex') + '  analytics.csv'
    assert(member(zip,'SHA256SUMS').toString().split('\n').includes(expected))
    rows.push(...parseReport(csv.toString(),run,item.name))
  }
  if (run.status !== 'completed') run.conclusion = 'pending'
  const payload = benchmark(run,rows)
  if (preview) console.log(JSON.stringify(payload))
  else await persist(payload)
  console.error('Verified benchmark rows:',rows.length)
  assert.equal(rows.length,45,'Incomplete run. Inspect upstream jobs before replay.')
}
