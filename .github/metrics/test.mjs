import {DatabaseSync} from 'node:sqlite'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
import {inventory,parseReport,benchmark,verifyRun} from './data.mjs'

const db = new DatabaseSync(':memory:')
db.exec(readFileSync(new URL('schema.sql',import.meta.url),'utf8'))
const write = q => db.prepare(q.sql).run(...q.params)
const entry = 'alpha 1.0.0 One ' + 'a'.repeat(64)
write(inventory('', '2026-01-01T00:00:00Z'))
write(inventory([entry,entry.replace('1.0.0','1.1.0'),entry.replace('alpha','beta')].join('\n'),'2026-01-01T01:00:00Z'))
assert.deepEqual(Object.values(db.prepare('SELECT packages,versions,files FROM registry_daily').get()),[2,3,3])
for (const bad of ['<html>',entry+'\n'+entry,entry+' broken',entry.slice(1,-3)])
  assert.throws(()=>inventory(bad,'now'))

const run = {id:100,run_attempt:1,head_sha:'a'.repeat(40),head_branch:"topic's",event:'push',created_at:'2026-01-01',conclusion:'failure'}
const source = {...run,status:'completed',path:'.github/workflows/native-c.yml',head_repository:{full_name:'moi-language/moil'}}
verifyRun(source,'100','1',run.head_sha)
for (const wrong of [{head_repository:{full_name:'fork/moil'}},{path:'.github/workflows/other.yml'},{run_attempt:2},{event:'pull_request'}]) {
  assert.throws(()=>verifyRun({...source,...wrong},'100','1',run.head_sha,true))
}
const header = 'schema,version,revision,run_id,attempt,target,level,workload,qualification,status,pairs,checksum,moi_p50_us,moi_p95_us,moi_p99_us,c_p50_us,c_p95_us,c_p99_us,ratio_ppm,lower_ppm,upper_ppm,rss'
const prefix = '1,dev-'+run.head_sha+','+run.head_sha+',100,1,aarch64-apple-darwin,-O2,'
const artifact = 'native-c-dev-'+run.head_sha+'-aarch64-apple-darwin-O2-100-1'
const csv = [header,prefix+'scalar,exploratory,pass,100,322638,1,2,3,1,2,3,1000000,900000,1010000,unmeasured',
  prefix+'array,exploratory,miss,100,809917188,2,3,4,1,2,3,2000000,1800000,2100000,unmeasured',
  prefix+'audio,exploratory,error,,,,,,,,,,,,unmeasured'].join('\n')
const rows = parseReport(csv,run,artifact)
write(benchmark({...run,conclusion:'pending'},[]))
for (const bad of [csv.replace('pass','miss'),csv.replace('322638','0'),csv.replace('100,1','100,2'),csv.replace('audio','array')])
  assert.throws(()=>parseReport(bad,run,artifact))
assert.throws(()=>benchmark(run,rows.concat(rows)))
write(benchmark(run,rows))
write(benchmark(run,rows))
write(benchmark({...run,conclusion:'pending'},[]))
assert.equal(db.prepare('SELECT conclusion FROM benchmark_runs').get().conclusion,'failure')
assert.equal(db.prepare('SELECT count(*) AS n FROM benchmark_dashboard').get().n,3)
write(benchmark({...run, run_attempt:2},[]))
assert.deepEqual(db.prepare('SELECT reported,missing,passed,missed,errors FROM benchmark_coverage ORDER BY attempt').all().map(Object.values),
  [[3,42,1,1,1],[0,45,0,0,0]])
assert.equal(db.prepare("SELECT moi_over_c FROM benchmark_dashboard WHERE workload='audio'").get().moi_over_c,null)
console.log('PASS registry snapshots, dashboard queries, report identity, negative cases and replay')
