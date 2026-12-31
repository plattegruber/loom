// Read only the approved B1 truss, its contact sheet and the new native R8 neighbour transforms.
const fs = require('node:fs'), path = require('node:path'), assert = require('node:assert/strict');
const studio = process.argv[2];
const truss = path.join(studio, 'handoffs/Receiving-truss-B1-G05-v01');
const hashes = {
  'Assembly.json':'f1abded7e2ed9aece0eea2ab61ae015650e03b05b5222ff551f970a8465181a2',
  'Contacts.csv':'3487e9150c66f79e84a6934405184e958c4b0ba57056e521fbc5b27db9ff9e11',
  'ReceivingTruss.mesh':'3e832028391806a824c038b8991fbb359e305415a3ac9a624355ec39523a41c7'
};
function approved(file) {
  const b=fs.readFileSync(path.join(truss,file));
  assert.equal(require('node:crypto').createHash('sha256').update(b).digest('hex'),hashes[file]);
  return b;
}
const assembly=JSON.parse(approved('Assembly.json'));
const center=assembly.seated_center_m;
const round = x=>Number(x.toFixed(6));
const contacts=approved('Contacts.csv').toString().trim().split(/\r?\n/).slice(1).map((line,i)=>{
  const [name,...values]=line.split(','), n=values.map(Number);
  const pos=n.slice(0,3), normal=n.slice(3,6);
  assert.equal(name,'PAD_0'+i);
  assert.deepEqual(pos.map(Math.abs),[14,9,11.22]);
  assert.deepEqual(normal,[0,0,Math.sign(pos[2])]);
  assert.deepEqual(pos.map((v,j)=>round(v+center[j])),n.slice(6,9));
  return {name,position_m:pos,normal};
});
assert.equal(new Set(contacts.map(c=>c.position_m.join(','))).size,8);
assert.equal(contacts.length,8);
const b=approved('ReceivingTruss.mesh');
assert.equal(b.toString('ascii',0,4),'ASH2');
assert.equal(b.readUInt32LE(4),assembly.module.tracks.length);
let off=8, triangles=0;
const low=[Infinity,Infinity,Infinity],high=low.map(x=>-x);
for (const track of assembly.module.tracks) {
  const [mode,frames,ref,nv,ni]=Array.from({length:5},(_,i)=>b.readInt32LE(off+4*i));
  assert.equal(mode,3); assert.equal(ref,-1); assert.equal(frames,track.samples);
  assert.equal(ni,track.triangles*3); triangles+=ni/3;
  off+=24;
  const poses=off; off+=40*frames;
  for(let j=0;j<3;j++){
    let vmin=Infinity,vmax=-Infinity;
    for(let i=0;i<nv;i++){
      const v=b.readFloatLE(off+56*i+4*j)/100-center[j];
      vmin=Math.min(vmin,v); vmax=Math.max(vmax,v);
    }
    for(let f=0;f<frames;f++) {
      const t=poses+40*f;
      assert.equal(b.readFloatLE(t+12+4*j),0); assert.equal(b.readFloatLE(t+24),1);
      assert.equal(b.readFloatLE(t+28+4*j),1);
      const d=b.readFloatLE(t+4*j);
      low[j]=Math.min(low[j],vmin+d); high[j]=Math.max(high[j],vmax+d);
    }
    if (frames>1 && j===0) assert.ok(vmin>30);
  }
  off+=nv*56+ni*4;
}
assert.equal(off,b.length); assert.equal(triangles,assembly.module.triangles);
const native=path.join(studio,'Rim/reviews/G05/v01/Assembly/Native');
const tracks=JSON.parse(fs.readFileSync(path.join(native,'tracks.json')));
const fd=fs.openSync(path.join(native,'Study.mesh'),'r');
let cursor=0;
function read(n) {
  const buf=Buffer.alloc(n);
  assert.equal(fs.readSync(fd,buf,0,n,cursor),n); cursor+=n; return buf;
}
const header=read(8); assert.equal(header.toString('ascii',0,4),'ASH2'); assert.equal(header.readUInt32LE(4),tracks.length);
let neighbour;
for(const [name] of tracks) {
  const head=read(24), frames=head.readInt32LE(4);
  if(name==='B1 span 98') {
    const a=read(40),v=Array.from({length:7},(_,i)=>a.readFloatLE(4*i));
    assert.ok(Math.abs(v[0]-63.44337)<0.00001 && Math.abs(v[2]+0.066438)<0.00001);
    assert.ok(Math.abs(2*Math.atan2(v[4],v[6])*180/Math.PI-0.12)<0.0001);
    neighbour={translation_m:v.slice(0,3),rotation_xyzw:v.slice(3)};
    break;
  }
  cursor+=40*frames;
  if(head.readInt32LE(8)<0)cursor+=head.readInt32LE(12)*56+head.readInt32LE(16)*4;
}
fs.closeSync(fd);assert.ok(neighbour);
const data={part:'R8-chord B1 G05 v01',axes:assembly.axis,origin:'Truss centre',seated_center_in_assembly_m:center,
  truss_only_swept_bounds_m:{min:low.map(round),max:high.map(round),size:high.map((v,i)=>round(v-low[i]))},
  positive_x_neighbour_in_assembly_frame:neighbour,contacts,source_sha256:hashes};
const json=JSON.stringify(data,null,2)+'\n';
const destination=path.join(__dirname,'../docs/plans/7a-b1.json');
if(process.argv[3]==='--write')fs.writeFileSync(destination,json);
else assert.equal(fs.readFileSync(destination,'utf8').replace(/\r\n/g,'\n'),json,'B1 fit record has changed');
console.log(triangles,data.truss_only_swept_bounds_m,neighbour);
