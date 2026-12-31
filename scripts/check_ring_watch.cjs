// Review one load, including any cold restarts. Only emit selected simulation facts.
// Usage: node scripts/check_ring_watch.cjs <watch directory> [resumed directory ...]
const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const {join} = require('node:path');
const roots = process.argv.slice(2);
assert(roots.length, 'Provide a watch directory');
const read = (d, name) => readFileSync(join(d, name), 'utf8');
const runs = roots.map(d => read(d, 'events.jsonl').trim().split(/\r?\n/).map(s => JSON.parse(s)));
const rows = runs.flat(), last = rows.at(-1);
const code = 'r8/1/B1-0002/1';
const receipt = 'installed/' + code;
const restarts = [];
for (let i=1; i<runs.length; i++) {
  const before = runs[i-1].at(-1), after = runs[i][0];
  for (const key of ['order','installed','stage','position_m','speed_mps','burn_g','withdrawal_m','pads','load'])
    assert.deepEqual(after[key], before[key], 'Restart boundary differs at ' + key);
  assert(runs[i].some(x => x.owner === 'physics'), 'No restored physics grant');
  restarts.push({stage:after.stage, speed_mps:after.speed_mps, locked:after.locked});
}
const radio = [];
const collecting = 'pickup/' + code;
let secured, lockCount=0;
let installed = false, active = false, receipts = 0, previous;
for (const r of rows) {
  if (r.speaking && previous?.speaking !== r.speaking) radio.push({at:r.at, words:r.speaking});
  assert.equal(r.installed[0], 'B1-0001');
  assert.equal(r.burn_g.length,8);
  assert(r.burn_g.every((v,i) => Number.isInteger(v) && v >= (previous?.burn_g[i] ?? 0) && v <= 110000));
  if (r.order === collecting || r.order === 'secured/'+code) {
    assert(!active && !installed && !r.speaking && r.last_heard === radio.at(-1)?.words);
    assert.equal(r.load,r.order === collecting ? null : 'B1-0002');
    assert.deepEqual(r.position_m,[66,-84,8]);
    assert.equal(r.speed_mps,0);
    assert(r.stage==='8'||r.stage==='9');
    assert(r.locked>=lockCount);
    lockCount=r.locked;
    if (r.pads.length) {
      assert.equal(r.pads.length,8);
      r.pads.forEach(([i,phase,ms,x,y,z,vx,vy,vz],index)=>{
        assert.equal(i,index);
        if (phase===3) {
          assert.equal(ms,3500);
          assert(Math.hypot(x,y,z)<=1502 && !Math.hypot(vx,vy,vz));
        }
      });
    }
    if (r.order==='secured/'+code) {
      assert.equal(r.stage,'9');
      assert.equal(lockCount,8);
      secured=r;
    }
  } else if (r.order === code) {
    if (rows[0].stage==='8') {
      assert(secured,'Pilot began moving before verified pickup');
      assert.equal(r.load,'B1-0002');
    }
    assert(!installed && !r.speaking && r.last_heard === radio.at(-1)?.words, 'Bad readback');
    active = true;
  } else if (r.order === receipt) {
    assert(active && Number(r.stage) >= 5);
    if (!installed) receipts++;
    installed = true;
  } else {
    assert.equal(r.order,'waiting');
    assert(!active && !installed && !r.speed_mps && !r.burn_g.some(Boolean));
  }
  assert.deepEqual(r.installed, installed ? {0:'B1-0001',1:'B1-0002'} : {0:'B1-0001'});
  if (['6','7'].includes(r.stage)) assert(installed);
  previous = r;
}
const log = roots.map(d => read(d,'flight.log')).join('\n');
assert(!/R8 (?:pickup hold|FlightWeave error|missed insertion|capture outside|JetSelect rejected)/.test(log));
const separation=log.match(/R8 PICK eight secured rack=([\d.]+) pair=([\d.]+) ticks=(\d+)/);
const seats=[...log.matchAll(/R8 PICK seat pad=(\d) gap=([\d.]+) speed=([\d.]+)/g)];
if(secured && active){
  assert.equal(new Set(seats.map(m=>m[1])).size,8);
  assert(seats.every(m=>+m[2]<=.0015 && +m[3]<=.0015));
  assert(separation && +separation[1]>0 && +separation[2]>6);
}
// The first steady vertical burn is a useful cross-check between clocks.
// Compare change in momentum per unit mass with the mass actually debited.
// Differencing drops the one-frame offset of the pre-integration velocity sample.
const lift = [...log.matchAll(/R8 POWER t=([\d.]+) progress=0\/([\d/]+) x=.*? v=([\d.]+)/g)]
  .map(m => ({time:+m[1], mass:196000-m[2].split('/').reduce((kg,g) => kg+Number(g)/1000,0), v:+m[3]}));
let liftCheck = null;
if (lift.length >= 2 && lift[0].time === 0 && lift[1].time >= 2) {
  const [a,b] = lift;
  const expected = 82000 * Math.log(a.mass/b.mass);
  const measured = b.v-a.v;
  assert(Math.abs(measured-expected) < .01, 'Opening impulse and metered mass disagree');
  liftCheck = {seconds:b.time, measured_dv_mps:measured, metered_dv_mps:+expected.toFixed(5)};
}
const approach = log.match(/R8 INSERT overshoot=([\d.]+) transverse=([\d.]+)/);
const capture = log.match(/R8 POWER leg=4 gap=([\d.]+) speed=([\d.]+) rad=([\d.]+)/);
const clear = log.match(/R8 CLEAR .*FlightWeave ticks (\d+)/);
if (installed) {
  assert(approach && capture);
  assert(+approach[1] <= .001 && +approach[2] <= .009);
  assert(+capture[1] < .004 && +capture[2] < .003 && +capture[3] < .0001);
}
if (last.stage === '7') {
  assert(clear && last.withdrawal_m?.length === 8);
  assert(last.withdrawal_m.every(x => Math.abs(x-12) <= .035001));
}
const stages = [...new Set(rows.filter(x => x.order !== 'waiting').map(r => r.stage))];
const output = {
  channel_mhz:407.125,
  radio:radio.map(r => ({start_s:r.at-radio[0].at, words:r.words})),
  stages, restarts, receipts, installed:last.installed, lift_check:liftCheck,
  pickup:secured && {
    locked:lockCount, transferred:active,
    worst_gap_m:Math.max(...seats.map(m=>+m[2])),
    worst_speed_mps:Math.max(...seats.map(m=>+m[3])),
    burn_kg:secured.burn_g.reduce((a,b)=>a+b)/1000,
    locked_pad_order:[...log.matchAll(/R8 PICK locked pad=(\d)/g)].map(m=>Number(m[1]))
  },
  film_frames:(log.match(/Tracing Screenshot "R\d+"/g) || []).length,
  acquisition_count:(log.match(/R8 POWER t=0\.0 /g)||[]).length,
  final_approach:approach && {overshoot_m:+approach[1], transverse_bound_m:+approach[2]},
  capture:capture && {gap_m:+capture[1], speed_mps:+capture[2], angle_rad:+capture[3]},
  flightweave_steps:clear && +clear[1], withdrawal_m:last.withdrawal_m,
  burn_g:last.burn_g, total_burn_kg:last.burn_g.reduce((a,b) => a+b,0)/1000
};
console.log(JSON.stringify(output,null,2));
