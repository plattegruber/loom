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
  destroyed() {
    document.removeEventListener("fullscreenchange", this.fullscreen)
    this.el.removeEventListener("keydown", this.keyboard)
  }
}

const token = document.querySelector('meta[name="csrf-token"]').content
const live = new window.LiveView.LiveSocket("/live", window.Phoenix.Socket, {
  params: {_csrf_token: token},
  hooks: {Radio, Gallery, RouteChart: window.RouteChart}
})
live.connect()
