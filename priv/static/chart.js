// Turns the survey into a picture for <loom-hologram>, which draws it.
// The survey is in metres in Unreal's quay frame: z up and left-handed. The hologram is
// y up and right-handed, so swapping the last two axes keeps every ship the right way round.
// Update on telemetry only. Never advance a ship here.
const place = ([x, y, z]) => [x, z, y]
const facing = ([x, y, z, w]) => [-x, -z, -y, w]
const hull = n => "H" + String(n).padStart(2, "0")

const ARGOSY = {
  id: "argosy", src: "/models/argosy.glb", at: [-91, 55, -670],
  // Shown until the model arrives, or when this server has none.
  stand: {
    tubes: [[-979,-675,46,52],[-707,-585,76,104],[-585,133,89,89],[133,172,103,105],[172,197,96,80]].map(t => [-91, 55, ...t]),
    boxes: [0,1,2].flatMap(i => [[-16,-3-208*i],[-166,-3-208*i]]).map(([x,y]) => [x, 0, y, 34, 33, 143])
  }
}
const KINDS = {
  skiff: {
    src: "/models/skiff-fleet.glb", long: 17,
    stand: { boxes: [[-5,0,0,9.6,1.8,.3],[2,0,0,4,2.4,2.4],[5.8,0,0,3.4,1.7,1.7]] },
    load: { boxes: [[2,0,0,3,1.7,1.7]] }
  }
}
// Orbit sees the H01 side, with the posts at the left. `tall` is the turn for a narrow screen.
const VIEWS = {
  orbit: { centre: [-91, 0, -310], reach: 900, turn: 1.12, tall: .55, tilt: .5 },
  plan: { centre: [-91, 0, -310], reach: 900, turn: Math.PI/2, tall: 0, tilt: Math.PI/2-.001, flat: true },
  post: { centre: [-91, 26, 406], reach: 150, turn: .5, tall: .5, tilt: .62 },
  follow: { craft: true, reach: 32, turn: .6, tilt: .36 }
}

// The line ahead explains intent. Lane corners are schematic. Only measured positions make the flown line.
function ahead(ship, bays, racks) {
  if (!ship.live) return []
  const [x, y, z] = ship.p, bay = bays[ship.bay-1], route = [ship.p]
  if (bay) {
    const sign = ship.bay <= 3 ? 1 : -1, outer = bay[0] + sign*(102+17*ship.id)
    if (ship.phase === "approaching") {
      if ((x-bay[0])*sign < -90 && y < 248) route.push([x,300,z])
      if ((x-bay[0])*sign < -90) route.push([outer,racks.A[1],26])
      if (Math.abs(y-bay[1]) > 1) route.push([outer,bay[1],bay[2]])
      route.push(bay)
    } else route.push([outer,bay[1],bay[2]],[outer,racks.A[1],26])
  } else if (y < 294 && ship.phase === "on_route") {
    route.push([x > -91 ? 93+17*ship.id : -275-17*ship.id, racks.A[1], 26])
  }
  if (ship.phase !== "waiting" && ship.phase !== "approaching") route.push(racks[ship.stop])
  return route
}
// An empty Skiff has a second leg, from A to B. It can lie exactly on the first, so it is drawn as a low arch.
function afterwards(ship, racks) {
  if (!ship.live || ship.cargo || ["waiting","approaching"].includes(ship.phase)) return []
  return Array.from({length: 17}, (_, i) => racks.A.map((n, k) => n + (racks.B[k]-n)*i/16 + (k === 2 ? 16*Math.sin(Math.PI*i/16) : 0)))
}

// A Dredger can be 60 km out. Its mark stands at the edge of the picture, in its true direction.
function beyond({ id, name, p }) {
  const [x, y, z] = p, far = Math.hypot(x+91, y+208, z-55)
  const reach = Math.hypot(x+91, y+310), k = Math.min(1, 860/reach)
  return { id, at: place([-91+(x+91)*k, -310+(y+310)*k, Math.max(-90, Math.min(200, 55+(z-55)*k))]), size: 7,
    name: name+" · "+(far < 1000 ? Math.round(far)+" m" : (far/1000).toFixed(far < 1e4 ? 1 : 0)+" km") }
}

function picture(scene, id, trail, steady, far = []) {
  // Without a chosen ship the picture shows the whole quay and no route.
  const ship = scene.ships.find(s => s.id === id) || {}, racks = scene.racks[(id || 1)-1], last = scene.racks.length-1
  const station = (key, word) => [
    ...scene.racks.map((r, i) => ({ id: key+i, at: place(r[key]), size: 3 })),
    { id: key, at: place(racks[key]), size: 7, lit: true, name: key+" · "+word, short: key }
  ]
  const line = (id, kind, points) => ({ id, kind, points: points.map(p => p && place(p)) })
  return {
    solids: [ARGOSY],
    crafts: scene.ships.map(s => ({
      id: s.id, kind: "skiff", name: "Skiff "+String(s.id).padStart(2,"0"), chosen: s.id === id,
      at: s.p && place(s.p), turn: s.q && facing(s.q), live: s.live, loaded: s.cargo, steady
    })),
    marks: [
      ...station("A","Pickup"), ...station("B","Delivery"), ...far.map(beyond),
      { id: "argosy", at: [-91, 150, -560], size: 0, name: "Argosy", place: true },
      ...scene.bays.map((bay, i) => ({ id: hull(i+1), at: place(bay), name: hull(i+1), faces: [i < 3 ? 1 : -1, 0, 0], size: ship.bay === i+1 ? 8 : 4,
        lit: ship.bay === i+1, state: ship.bay === i+1 && ship.phase === "fueling" ? "active" : null }))
    ],
    lines: [
      line("rail-a","rail",[scene.racks[0].A, scene.racks[last].A]), line("rail-b","rail",[scene.racks[0].B, scene.racks[last].B]),
      line("flown","flown",trail.map(([t, p]) => p)), line("ahead","ahead",ahead(ship, scene.bays, racks)), line("later","later",afterwards(ship, racks))
    ]
  }
}

window.RouteChart = {
  mounted() {
    import("/ui/loom-model.js").then(() => customElements.whenDefined("loom-hologram")).then(() => this.start()).catch(console.error)
  },
  start() {
    if (!this.el.isConnected) return
    this.image = this.el.querySelector("loom-hologram")
    this.image.axes = [["X",[1,0,0]],["Y",[0,0,1]],["Z",[0,1,0]]]
    this.image.set({ views: VIEWS, kinds: KINDS })
    const choices = this.el.querySelector(".l-choice")
    choices.addEventListener("change", e => this.look(e.target.value))
    this.el.querySelectorAll("[data-zoom]").forEach(b => b.onclick = () => b.dataset.zoom === "fit" ? this.look("orbit") : this.image.zoom(Number(b.dataset.zoom)))
    this.el.addEventListener("loom-view", e => this.choose(e.detail.view))
    // The map follows its own links. Watch asks the page to stay with that ship.
    this.el.addEventListener("loom-pick", e => this.el.dataset.far ? this.pushEvent("watch", { id: "skiff-"+e.detail.id })
      : this.el.closest(".deck").querySelector(`.choose a[href="/map/${e.detail.id}"]`)?.click())
    this.sync()
    this.image.look("orbit", true)
  },
  choose(view) { this.el.querySelector(`.l-choice input[value=${view}]`).checked = true },
  look(view) { this.choose(view); this.image.look(view) },
  sync() {
    if (!this.image) return
    if (this.lost) { this.id = undefined; this.lost = false }
    const scene = JSON.parse(this.el.dataset.state), id = Number(this.el.dataset.id) || null, now = Number(this.el.dataset.at)
    const ship = scene.ships.find(s => s.id === id)
    // Glide only between neighbouring samples from a live link.
    const steady = this.stamp && now > this.stamp && now-this.stamp <= 2
    if (this.id !== id) {
      this.trail = JSON.parse(this.el.dataset.trail)
      this.id = id
      this.stamp = this.trail.at(-1)?.[0] || 0
    }
    if (now-this.stamp > 3) this.trail.push([now, null])
    if (now !== this.stamp) this.trail.push([now, ship?.live ? ship.p : null])
    this.stamp = now
    this.trail = this.trail.filter(([t]) => now-t < 300)
    const follow = this.el.querySelector(".l-choice input[value=follow]")
    follow.disabled = !ship?.p
    if (follow.checked && !ship?.p) this.look("orbit")
    for (const s of scene.ships) s.live = s.live && !!s.p
    this.image.show(picture(scene, id, this.trail, steady, JSON.parse(this.el.dataset.far || "[]")))
  },
  updated() { this.sync() },
  disconnected() { this.lost = true; this.image?.toggleAttribute("weak", true) },
  reconnected() { this.image?.toggleAttribute("weak", false); this.sync() }
}
