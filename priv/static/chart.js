// Orthographic 3D chart. All world coordinates are metres relative to H01.
// Draw on telemetry, interaction and resize only. Never advance a ship here.
window.RouteChart = {
  mounted() {
    const root = this.el, canvas = root.querySelector("canvas")
    const ctx = canvas.getContext("2d"), buttons = root.querySelectorAll("[data-view]")
    const amber = "#ffc581", mint = "#7fe1d2", ice = "#a3cee6"
    let mode = "orbit", yaw = 1.16, pitch = .84, zoom = 1
    let press, markers = []
    let drag, scene, id, trail, stamp, target, frame, narrow, moving = [], arrived = 0
    const clamp = (n,l,h) => Math.min(h, Math.max(l,n))
    let timer
    const schedule = () => { clearTimeout(timer); if (!frame) frame = requestAnimationFrame(draw) }
    const sync = () => {
      const prior = scene
      if(this.lost){ trail=[]; id=undefined; this.lost=false }
      scene = JSON.parse(root.dataset.state)
      const next = Number(root.dataset.id), now = Number(root.dataset.at)
      target = scene.ships.find(s => s.id === next)
      moving = []
      if (id === next && prior && now>stamp && now-stamp<=2 && !matchMedia("(prefers-reduced-motion: reduce)").matches) {
        for(const ship of scene.ships) {
          const old = prior.ships.find(s => s.id===ship.id)
          if(!ship.live || !old?.live) continue
          const dist = Math.hypot(...ship.p.map((n,i)=>n-old.p[i]))
          if(dist>.02 && dist<12) moving.push([ship,old.p,ship.p])
        }
        arrived = performance.now()
      }
      if (id !== next) {
        trail = JSON.parse(root.dataset.trail)
        id = next
        stamp = trail.at(-1)?.[0] || 0
      }
      if (now - stamp > 3) trail.push([now,null])
      if (now !== stamp) trail.push([now, target.live ? target.p : null])
      stamp = now
      trail = trail.filter(([t]) => now-t < 300)
      if (mode === "follow" && !target.p) set("orbit")
      schedule()
    }
    const set = action => {
      if (action === "in" || action === "out") zoom = clamp(zoom * (action === "in" ? 1.35 : 1/1.35), .45, 16)
      else {
        mode = action === "fit" ? "orbit" : action
        yaw = mode === "plan" ? (narrow ? 0 : Math.PI/2) : mode === "post" ? 0 : narrow ? .26 : 1.16
        pitch = mode === "plan" ? Math.PI/2 : mode === "post" ? 1.12 : .84
        zoom = 1
      }
      schedule()
    }
    for (const b of buttons) b.onclick = () => set(b.dataset.view)
    const rotate = (x,y) => {
      if (mode === "plan") mode = "orbit"
      yaw += x
      pitch = clamp(pitch+y,-1.55,Math.PI/2)
      schedule()
    }
    canvas.onpointerdown = e => {
      if (!e.isPrimary) return
      press = drag = e
      canvas.setPointerCapture(e.pointerId)
    }
    canvas.onpointermove = e => {
      if (!drag || drag.pointerId !== e.pointerId) return
      rotate((e.clientX-drag.clientX)*.008, (e.clientY-drag.clientY)*.008)
      drag = e
    }
    canvas.onpointerup = e => {
      if(press?.pointerId!==e.pointerId || Math.hypot(e.clientX-press.clientX,e.clientY-press.clientY)>5)return
      const bounds=canvas.getBoundingClientRect()
      const rank=markers.map(([key,x,y])=>[Math.hypot(e.clientX-bounds.left-x,e.clientY-bounds.top-y),key]).sort((a,b)=>a[0]-b[0])
      if(rank.length && rank[0][0]<17 && rank[0][1]!==id)
        root.closest(".deck").querySelector('.choose a[href="/map/'+rank[0][1]+'"]')?.click()
    }
    canvas.onlostpointercapture = () => { drag = null }
    canvas.onwheel = e => {
      if (e.ctrlKey || e.metaKey) return
      e.preventDefault()
      zoom = clamp(zoom*Math.exp(-e.deltaY*.0015),.45,16)
      schedule()
    }
    canvas.onkeydown = e => {
      const step = {ArrowLeft:[-.1,0],ArrowRight:[.1,0],ArrowUp:[0,.1],ArrowDown:[0,-.1]}[e.key]
      if (step) rotate(...step)
      else if (["+","=","-","Home"].includes(e.key)) set(e.key==="Home" ? "fit" : e.key==="-" ? "out" : "in")
      else return
      e.preventDefault()
    }
    function draw() {
      frame = 0
      if (document.hidden) return
      const w = canvas.clientWidth, h = canvas.clientHeight
      if (!w || !h) return
      if(narrow!==(w<h)) {
        narrow=w<h
        if(mode==="orbit" || mode==="plan")set(mode)
      }
      const ratio = Math.min(devicePixelRatio,2)
      if (canvas.width !== Math.round(w*ratio) || canvas.height !== Math.round(h*ratio)) {
        canvas.width = Math.round(w*ratio); canvas.height = Math.round(h*ratio)
      }
      ctx.setTransform(ratio,0,0,ratio,0,0)
      ctx.clearRect(0,0,w,h)
      for (const b of buttons) {
        if (b.dataset.view === "follow") b.disabled = !target.p
        if (["plan","orbit","follow","post"].includes(b.dataset.view)) b.setAttribute("aria-pressed",String(b.dataset.view===mode))
      }
      const follow = mode==="follow", post = mode==="post"
      // Interpolate between received samples for 0.8 s. Do not extrapolate.
      const mix = Math.min(1,(performance.now()-arrived)/800)
      for(const [ship,a,b] of moving)ship.p = a.map((n,i)=>n+(b[i]-n)*mix)
      const center = follow ? target.p : post ? [-91,406,26] : [-91,-248,0]
      const scale = zoom * (follow ? Math.min(w,h)/105 : post ? Math.min(w,h)/300 : narrow ? Math.min((w-40)/1180,(h-106)/1540) : Math.min((w-84)/1680,(h-90)/1050))
      const c = Math.cos(yaw), s = Math.sin(yaw), u = Math.cos(pitch), v = Math.sin(pitch)
      const project = ([x,y,z]) => {
        x-=center[0]; y-=center[1]; z-=center[2]
        const depth = y*c - x*s
        return [w*.5+scale*(x*c+y*s),h*.52-scale*(depth*v+z*u),depth*u-z*v]
      }
      const path = (pts,line,width=1,fill=null,dash=[]) => {
        ctx.beginPath()
        for (let i=0;i<pts.length;i++) ctx[i?"lineTo":"moveTo"](pts[i][0],pts[i][1])
        if (fill) {ctx.closePath();ctx.fillStyle=fill;ctx.fill()}
        if (line) {ctx.lineWidth=width;ctx.strokeStyle=line;ctx.setLineDash(dash);ctx.stroke();ctx.setLineDash([])}
      }
      const txt = (label,x,y,color,size=11) => {
        ctx.font=size+"px Plex, monospace";ctx.fillStyle=color
        ctx.lineWidth=4;ctx.strokeStyle="#0a131b";ctx.strokeText(label,x,y);ctx.fillText(label,x,y)
      }
      const dot = ([x,y],r,color,ring=false) => {
        ctx.beginPath();ctx.arc(x,y,r,0,2*Math.PI)
        if (ring) {ctx.lineWidth=1.4;ctx.strokeStyle=color;ctx.stroke()}
        else {ctx.fillStyle=color;ctx.fill()}
      }
      const grid = follow ? 10 : post ? 25 : 100
      for(let i=-14;i<=14;i++) for(let dim=0;dim<2;dim++){
        const points = [-14,14].map(k=>project([0,1].map(j=>grid*(Math.round(center[j]/grid)+(j===dim?i:k))).concat(follow||post?center[2]:-120)))
        path(points,i%5?"#7299b11b":"#7299b12d")
      }
      // Faceted proxy hull, with spherical tanks and six service galleries.
      const faces = []
      function solid(ends,cols,stroke="#80b4c44f"){
        const sides = ends[0].length
        for(let i=0;i<sides;i++){
          const j=(i+1)%sides
          const face=[ends[0][i],ends[0][j],ends[1][j],ends[1][i]].map(project)
          faces.push([face.reduce((n,p)=>n+p[2],0)/4,face,cols[i%cols.length],stroke])
        }
        for(const edge of ends){
          const f=edge.map(project)
          faces.push([f.reduce((n,p)=>n+p[2],0)/sides,f,cols[0],stroke])
        }
      }
      const steel=["#1f3848","#315163","#476976","#537787","#3a6274","#2b4a5f","#223d4d","#203746","#172938","#102331","#162f40","#1d3646"]
      const tube=(y1,y2,r1,r2,cols=steel) => solid([y1,y2].map((y,i)=>steel.map((_,n)=>{
        const a=n*Math.PI/6,r=i?r2:r1
        return [-91+r*Math.cos(a),y,55+r*Math.sin(a)]
      })),cols)
      const box=(x,y,z,a,b,d,colors) => solid([-1,1].map(t=>[[-1,-1],[-1,1],[1,1],[1,-1]].map(([i,j])=>[x+i*a/2,y+t*b/2,z+j*d/2])),colors)
      tube(-979,-675,46,52)
      for(let i=0;i<7;i++) tube(-968+i*40,-950+i*40,56,56)
      tube(-707,-585,76,104);tube(-585,133,89,89)
      for(let y=-584;y<145;y+=52) tube(y,y+5,93,93)
      tube(133,172,103,105);tube(172,197,96,80,["#182e3a","#345165"])
      for(const [x,y,z] of scene.bays) {
        box(x>0?-16:-166,y,z,34,143,33,["#1b3442","#4e7380","#243d4a","#314b55"])
      }
      for(const [depth,f,color,edge] of faces.sort((a,b)=>b[0]-a[0]))path(f,edge,.65,color)
      // Tanks sit below the hull. Hide their upper faces from above.
      if(v<.5) for(let j=0;j<6;j++) for(let side of [-1,1]){
        const [x,y]=project([-91+55*side,-550+j*110,-97]),r=scale*48
        const g=ctx.createRadialGradient(x-r*.4,y-r*.5,0,x,y,r)
        g.addColorStop(0,"#51758a");g.addColorStop(1,"#132331");dot([x,y],r,g)
      }
      const racks = scene.racks[id-1]
      const glow = (pts,color)=>{path(pts,"#08131dcc",4);path(pts,color,1.6)}
      for (const station of ["A","B"]) {
        const color=station==="A"?amber:ice
        glow(scene.racks.map(r=>project(r[station])),color)
        for(const rack of scene.racks)dot(project(rack[station]),post?3:1.5,color)
        const [x,y]=project(racks[station])
        dot([x,y],5,color,true)
        const [rx,ry]=project(scene.racks[7][station])
        const bearing = station==="A"?1:-1
        if(post) txt(station+(w>480?(bearing>0?"  PICKUP":"  DELIVERY"):""),rx-6,ry-27,color,12)
        else if(!follow) txt(station+(w>720?(bearing>0?"  PICKUP":"  DELIVERY"):""),rx+6,ry+bearing*27,color,12)
        else txt(station,x-5,y-20,color,12)
      }
      const [ax,ay]=project([-91,-722,105])
      txt("ARGOSY",ax-20,ay-18,"#b1cad9",12)
      scene.bays.forEach((bay,i)=>{
        const [x,y]=project(bay), active=target.bay===i+1
        const color=active?amber:"#94b4c8"
        dot([x,y],active?5:2.6,color)
        if(active || (scale>.28 && !post))txt("H0"+(i+1),x-9,y+(i<3?17:-10),color,10)
      })
      // The dashed polyline explains intent. Lane corners are schematic.
      // Only measured positions enter the solid trail.
      let segment=[]
      for (const [t,sample] of trail){
        const point=t===stamp && sample ? target.p : sample
        if(point)segment.push(project(point))
        else {if(segment.length>1)glow(segment,mint);segment=[]}
      }
      if(segment.length>1)glow(segment,mint)
      if(target.live){
        const [x,y,z]=target.p, bay=scene.bays[target.bay-1]
        const route=[target.p]
        if(bay){
          const sign=target.bay<=3?1:-1
          const outer=bay[0]+sign*(102+17*id)
          if(target.phase==="approaching"){
            if((x-bay[0])*sign < -90 && y<248)route.push([x,300,z])
            if((x-bay[0])*sign < -90)route.push([outer,racks.A[1],26])
            if(Math.abs(y-bay[1])>1)route.push([outer,bay[1],bay[2]])
            route.push(bay)
          } else {
            route.push([outer,bay[1],bay[2]],[outer,racks.A[1],26])
          }
        } else if(y<294 && target.phase==="on_route"){
          const lane=x> -91?93+17*id:-275-17*id
          route.push([lane,racks.A[1],26])
        }
        if(target.phase!=="waiting" && target.phase!=="approaching"){
          route.push(racks[target.stop])
          // The second leg can double back exactly over the first. Offset
          // its faint dots in screen space rather than moving either stop.
          if(!target.cargo){
            const [a,b]=[racks.A,racks.B].map(project)
            const theta=Math.atan2(b[1]-a[1],b[0]-a[0])
            const off=([x,y])=>[x-5*Math.sin(theta),y+5*Math.cos(theta)]
            path([a,off(a),off(b),b],"#fbc173ad",1.5,null,[2,4])
          }
        }
        const plan=route.map(project)
        path(plan,amber,2.3,null,[6,5])
        // Use one arrow on the next visible segment for direction of travel.
        for(let i=1;i<plan.length;i++){
          const [x,y]=plan[i-1], dx=plan[i][0]-x, dy=plan[i][1]-y
          if(Math.hypot(dx,dy)<34)continue
          ctx.save()
          ctx.translate(x+dx*.6,y+dy*.6)
          ctx.rotate(Math.atan2(dy,dx))
          path([[5,0],[-5,-4],[-3,0],[-5,4]],"#151a1e",1,amber)
          ctx.restore()
          break
        }
      }
      markers=[]
      const pad=n=>String(n).padStart(2,"0")
      for(const ship of [...scene.ships].sort((a,b)=>Number(a.id===id)-Number(b.id===id))){
        if(!ship.p)continue
        const [x,y]=project(ship.p), chosen=ship.id===id
        markers.push([ship.id,x,y])
        const color=!ship.live?"#9aa4ad":chosen?"#ffcf8c":"#d4edf6"
        const [qx,qy,qz,qw]=ship.q
        const front=[1-2*(qy*qy+qz*qz),2*(qx*qy+qw*qz),2*(qx*qz-qw*qy)]
        const ahead=project(ship.p.map((v,i)=>v+front[i]))
        const angle=Math.atan2(ahead[1]-y,ahead[0]-x)
        const size=clamp(14*scale,chosen?15:9,220)
        if(size>32){
          // The courier's 14 m cage, fin, clamp and cartridge turn with the body quaternion.
          const side=[2*(qx*qy-qw*qz),1-2*(qx*qx+qz*qz),2*(qy*qz+qw*qx)]
          const up=[2*(qx*qz+qw*qy),2*(qy*qz-qw*qx),1-2*(qx*qx+qy*qy)]
          const local=(a,b,d)=>project(ship.p.map((n,i)=>n+a*front[i]+b*side[i]+d*up[i]))
          const panel=[[-9.8,0,-.9],[-.1,0,-.9],[-.1,0,.9],[-9.8,0,.9]]
          const paint=chosen?"#f38a63":"#7396aa"
          path(panel.map(p=>local(...p)),paint,1.5,"#264864")
          for(let j=1;j<8;j++)path([local(-j*1.2,0,-.9),local(-j*1.2,0,.9)],ice,.65)
          path([local(3,0,0),local(4.2,0,0)],color,Math.max(2,scale*1.35))
          if(ship.cargo)path([local(1,0,0),local(3,0,0)],mint,scale*1.2)
          for(let a of [-1,1]){
            path([local(0,a,-1),local(3.5,a,-1),local(3.5,a,1),local(0,a,1),local(0,a,-1)],paint,2)
            for(let b of [-1,1])path([local(0,a,b),local(0,-a,b)],paint,1.5)
          }
        } else {
          ctx.save();ctx.translate(x,y);ctx.rotate(angle)
          ctx.scale(size/14,size/14)
          ctx.fillStyle="#08121c";ctx.fillRect(-7,-1.75,14,3.5)
          ctx.fillStyle=color;ctx.fillRect(-7,-.66,8,1.32)
          ctx.fillStyle=chosen?"#ee7550":"#83a7bf";ctx.fillRect(.7,-1.6,3.6,3.2)
          ctx.fillStyle=ship.cargo?mint:"#15202b";ctx.fillRect(1.3,-.9,2.4,1.8)
          ctx.fillStyle=color;ctx.fillRect(4.3,-.82,2.7,1.64)
          ctx.restore()
        }
        if (chosen) {
          dot([x,y],Math.max(12,size*.76),color,true)
          const left=x>w-118 || (!post && !follow && ship.p[1]>300), below=y<115 || (post && ship.id<=3), dx=left?-1:1, dy=below?1:-1
          const off=clamp(size*.72,32,86)
          path([[x+dx*10,y+dy*10],[x+dx*off,y+dy*off],[x+dx*(off+61),y+dy*off]],color)
          txt("SKIFF "+pad(id),x+dx*off-(left?60:0),y+dy*off-5,color,12)
        } else if(scale>.5 || Math.hypot(...project(target.p||center).slice(0,2).map((n,i)=>n-[x,y][i]))>42) {
          txt(pad(ship.id),x+7,y+4,color,10)
        }
      }
      const meters=[1,2,5,10,20,50,100,200,500,1000].find(n=>n*scale>=42)||1000
      path([[16,h-22],[16,h-17],[16+meters*scale,h-17],[16+meters*scale,h-22]],ice)
      txt(meters+" m",16,h-28,ice)
      if(moving.length){
        for(const [ship,,to] of moving)ship.p=to
        if(mix<1) timer=setTimeout(schedule,82)
        else moving=[]
      }
      for(const [i,label,color] of [[0,"X","#dd897d"],[1,"Y",mint],[2,"Z",ice]]){
        const a=project(center),b=project(center.map((k,j)=>k+(i===j?22/scale:0)))
        const dx=b[0]-a[0],dy=b[1]-a[1]
        path([[w-43,46],[w-43+dx,46+dy]],color,1.3)
        txt(label,w-46+dx*1.34,50+dy*1.34,color,10)
      }
    }
    const size = new ResizeObserver(schedule)
    size.observe(canvas)
    document.addEventListener("visibilitychange",schedule)
    this.redraw = sync
    this.dispose = () => {
      clearTimeout(timer)
      size.disconnect()
      document.removeEventListener("visibilitychange",schedule)
      cancelAnimationFrame(frame)
    }
    sync()
  },
  updated() { this.redraw() },
  disconnected() {
    this.lost=true
    this.el.closest(".orbital").classList.add("chart-stale")
  },
  reconnected() {
    this.el.closest(".orbital").classList.remove("chart-stale")
    this.redraw()
  },
  destroyed() { this.dispose() }
}
