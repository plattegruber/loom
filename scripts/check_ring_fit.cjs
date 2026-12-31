// node scripts/check_ring_fit.cjs <Ashgrove studio directory> <DT01/Flight0.mesh>
// Flat B1 contact planes and the moving DT-01 shoe, in metres.
// Rerun check_b1.cjs first to verify the fixed truss and contact sheet hashes.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const [studio, dronePath] = process.argv.slice(2);
const b1 = require('../docs/plans/7a-b1.json');
const truss = fs.readFileSync(path.join(studio,'handoffs/Receiving-truss-B1-G05-v01/ReceivingTruss.mesh'));
const rig = fs.readFileSync(dronePath);
assert.equal(truss.toString('ascii',0,4),'ASH2');
assert.equal(rig.readUInt32LE(0),0x31525444);
const slack=0.00001;
const rims=b1.contacts.map(()=>[0,0]);
const datum=b1.seated_center_in_assembly_m;
for(let i=0,o=8;i<truss.readUInt32LE(4);i++){
  const frames=truss.readUInt32LE(o+4), nv=truss.readUInt32LE(o+12), ni=truss.readUInt32LE(o+16);
  const root=o+24;
  o=root+40*frames;
  if(frames===1){
    for(let j=0;j<nv;j++){
      const coord=k=>truss.readFloatLE(o+56*j+k*4)/100+truss.readFloatLE(root+k*4)-datum[k];
      const x=coord(0),y=coord(1),z=coord(2);
      const index=(x>0?2:0)+(y>0?1:0)+(z>0?4:0);
      const [a,b,c]=b1.contacts[index].position_m;
      const radius=Math.hypot(x-a,y-b);
      if(radius>1.05)continue;
      const height=(z-c)*Math.sign(c);
      assert(height<slack,'Hardware crosses the pad face');
      if(Math.abs(radius-.95)<slack){
        if(Math.abs(height)<slack)rims[index][0]++;
        if(Math.abs(height+.06)<slack)rims[index][1]++;
      }
    }
  }
  o+=nv*56+ni*4;
}
assert(rims.length===8 && rims.every(([a,b])=>a>=8&&b>=8));
const tops=Array(8).fill(-Infinity);
let radius=0;
for(let i=0,o=8;i<rig.readUInt32LE(4);i++){
  const part=rig.readUInt32LE(o),nv=rig.readUInt32LE(o+16),ni=rig.readUInt32LE(o+20);
  o+=24;
  for(let j=0;j<nv;j++,o+=56){
    // Apply the rig's quarter-turn first, then the translations in DT01.cpp.
    const x=-rig.readFloatLE(o+4),y=rig.readFloatLE(o),z=rig.readFloatLE(o+8);
    const dx=part===4?.117:part===5?-.117:0;
    const dy=part===6?.117:part===7?-.117:0;
    const top=z+(part>=2?.34:0)+(part>=4?.001:part===3?-.043:0);
    tops[part]=Math.max(tops[part],top);
    if(top>1.63)radius=Math.max(radius,Math.hypot(x+dx,y+dy));
  }
  o+=ni*4;
}
// Shoe and catches extend monotonically. Their locked positions are deepest.
assert(tops.every(h=>Number.isFinite(h) && h<=1.67+slack));
for(const part of [2,4,5,6,7])assert(Math.abs(tops[part]-1.67)<slack);
assert(radius<.95);
console.log(JSON.stringify({pads:rims.length,reach_m:Math.max(...tops),locked_outer_radius_m:radius,radial_margin_m:.95-radius}));
