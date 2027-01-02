// A low-propellant test changes the shared watch. Confirm before LiveView pushes it.
document.addEventListener("click", event => {
  const test = event.target.closest('button[phx-click="test_low"]')
  if (test && !window.confirm(test.dataset.confirm)) {
    event.preventDefault()
    event.stopImmediatePropagation()
  }
}, true)

// Local audio stays separate from the watch.
const Radio = {
  mounted() {
    this.button = this.el.querySelector("#sound")
    this.button.hidden = !window.AudioContext
    this.button.onclick = async () => {
      if (this.audio) {
        await this.audio.close()
        this.audio = null
      } else {
        this.audio = new AudioContext()
        await this.audio.resume()
        this.squelch()
      }
      this.button.setAttribute("aria-pressed", String(!!this.audio))
    }
    this.previous = {...this.el.dataset}
  },
  updated() {
    const {signal, channel, paused} = this.el.dataset
    const log = this.el.querySelector(".log")
    if (channel !== this.previous.channel || paused !== this.previous.paused) {
      log.scrollTop = 0
    } else if (signal && signal !== this.previous.signal && paused === "false") {
      if (log.scrollTop < 8) log.scrollTop = 0
      if (this.audio && !document.hidden) this.squelch()
    }
    this.previous = {...this.el.dataset}
  },
  squelch() {
    const ctx = this.audio
    const source = ctx.createBufferSource()
    const buffer = ctx.createBuffer(1, Math.floor(ctx.sampleRate * 0.115), ctx.sampleRate)
    const samples = buffer.getChannelData(0)
    for (let i = 0; i < samples.length; i++) {
      samples[i] = (Math.random() - 0.5) * 0.19 * (1 - i / samples.length) ** 2
    }
    const filter = ctx.createBiquadFilter()
    filter.type = "bandpass"
    filter.frequency.value = 1550
    source.buffer = buffer
    source.connect(filter).connect(ctx.destination)
    source.start()
  },
  destroyed() { this.audio?.close() }
}

const Gallery = {
  mounted() {
    const button = this.el.querySelector("#expand")
    button.onclick = async () => {
      if (document.fullscreenElement) return document.exitFullscreen()
      if (this.el.classList.contains("large")) return this.updateSize(false)
      try {
        await this.el.requestFullscreen()
      } catch {
        this.updateSize(true)
      }
    }
    this.updateSize = active => {
      this.active = active
      this.el.classList.toggle("large", active)
      button.setAttribute("aria-pressed", String(active))
      button.title = active ? "Exit expanded view" : "Expand observation deck"
      button.setAttribute("aria-label", button.title)
    }
    this.fullscreen = () => this.updateSize(document.fullscreenElement === this.el)
    this.keyboard = event => {
      if (event.key === "Escape") this.updateSize(false)
      if (!["ArrowLeft","ArrowRight"].includes(event.key)) return
      const frames = Array.from(this.el.querySelectorAll(".stills button"))
      const current = frames.findIndex(el => el.getAttribute("aria-pressed") === "true")
      const next = frames[(current + (event.key === "ArrowRight" ? 1 : -1) + frames.length) % frames.length]
      next.focus()
      next.click()
      event.preventDefault()
    }
    document.addEventListener("fullscreenchange", this.fullscreen)
    this.el.addEventListener("keydown", this.keyboard)
  },
  // Live readings patch the deck every second. Keep the size this viewer chose.
  updated() { this.updateSize(!!this.active) },
  destroyed() {
    document.removeEventListener("fullscreenchange", this.fullscreen)
    this.el.removeEventListener("keydown", this.keyboard)
  }
}

// Pages converted to the Loom UI library carry its room light. The rest never load it.
const Look = {
  mounted() { import("/ui/loom-ui.js").catch(console.error) }
}

// The model and its renderer are large. Fetch them only for a deck that shows the vessel.
const Vessel = {
  mounted() { import("/ui/loom-model.js").catch(console.error) }
}

// Observations from the 30 fps pickup film. Playback is local to this viewer.
const RingReplay = {
  mounted() {
    const video = this.el.querySelector("video")
    const rows = this.el.querySelectorAll("[data-pad]")
    const markers = [[646,751,10752],[742,847,13126],[702,807,12119],[700,805,12284],[718,823,12678],[728,833,13132],[795,900,14353],[778,883,14664]]
    const update = () => {
      const frame = Math.floor(video.currentTime*30 + .001)
      let count = 0
      rows.forEach((row,i)=>{
        const [seat, lock, grams] = markers[i]
        const locked = frame >= lock
        if (locked) count++
        row.classList.toggle("secured", locked)
        row.querySelector("strong").textContent = locked ? "Locked" :
          frame < seat ? "Flying" : frame < seat+60 ? "Extending" : "Latching"
        row.querySelector("small").textContent = locked ? (grams/1000).toFixed(2)+" kg" : "—"
      })
      this.el.querySelector("[data-count]").textContent = count+" / 8"
      this.el.querySelector("[data-decision]").textContent = frame >= 919 ?
        "The pilot has control. The eight drones used 103.108 kg before lift." :
        count === 8 ? "All eight locked. Waiting for custody." : "The rack holds the truss. Fuel used appears at lock."
    }
    this.el.querySelectorAll("[data-seek]").forEach(b=>b.onclick=()=>{
      video.currentTime=Number(b.dataset.seek)
      video.play().catch(()=>{})
    })
    video.ontimeupdate=video.onseeked=update
    update()
  }
}

const token = document.querySelector('meta[name="csrf-token"]').content
const live = new window.LiveView.LiveSocket("/live", window.Phoenix.Socket, {
  params: {_csrf_token: token},
  hooks: {Radio, Gallery, Look, Vessel, RingReplay, RouteChart: window.RouteChart}
})
live.connect()
