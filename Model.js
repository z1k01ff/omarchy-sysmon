.pragma library

// Everything read from a command passes through here before it is shown:
// numbers become finite numbers, names are cut, lists are bounded. No QML.

function number(value, max) {
  var n = Number(value)
  if (!isFinite(n) || n < 0) return 0
  return max === undefined ? n : Math.min(n, max)
}

function share(part, whole) { return whole > 0 ? Math.min(100, Math.round(100 * part / whole)) : 0 }

// A line of probe.sh, or null when it isn't one. Sizes come out in bytes.
function reading(line) {
  if (typeof line !== "string" || line.length > 16000 || line.charAt(0) !== "{") return null
  var raw
  try { raw = JSON.parse(line) } catch (e) { return null }
  if (!raw || !raw.mem || !raw.disk || !Array.isArray(raw.cores) || !Array.isArray(raw.load)) return null

  var out = {
    cpu: Math.round(number(raw.cpu, 100)),
    cores: raw.cores.slice(0, 256).map(function(c) { return number(c, 100) }),
    load: raw.load.slice(0, 3).map(function(l) { return number(l) }),
    temp: Math.round(number(raw.temp, 200)),
    mem: {
      total: number(raw.mem.total) * 1024,
      used: number(raw.mem.used) * 1024,
      cache: number(raw.mem.cache) * 1024,
      swapTotal: number(raw.mem.swapTotal) * 1024,
      swapUsed: number(raw.mem.swapUsed) * 1024
    },
    disk: {
      total: number(raw.disk.total),
      used: number(raw.disk.used),
      free: number(raw.disk.free),
      busy: Math.round(number(raw.disk.busy, 100)),
      read: number(raw.disk.read),
      write: number(raw.disk.write)
    },
    gpu: raw.gpu ? {
      own: raw.gpu.own === true,
      used: number(raw.gpu.used),
      total: number(raw.gpu.total),
      load: Math.round(number(raw.gpu.load, 100)),
      temp: Math.round(number(raw.gpu.temp, 200))
    } : null,
    kind: ["laptop", "convertible", "tablet"].indexOf(raw.chassis) >= 0 ? "laptop"
      : raw.chassis === "desktop" ? "desktop" : "server"
  }
  out.ram = share(out.mem.used, out.mem.total)
  out.vram = out.gpu ? share(out.gpu.used, out.gpu.total) : 0
  // Counted the way df does: rounded up, without the space kept from ordinary users.
  var room = out.disk.used + out.disk.free
  out.space = room > 0 ? Math.ceil(100 * out.disk.used / room) : 0
  return out
}

// 0 fine, 1 running low, 2 almost out
var limits = { cpu: [101, 85], ram: [80, 90], vram: [80, 90], space: [85, 95] }
function severity(metric, pct) {
  return pct >= limits[metric][1] ? 2 : (pct >= limits[metric][0] ? 1 : 0)
}
function worst(view) {
  return Math.max(severity("cpu", view.cpu), severity("ram", view.ram), severity("space", view.space),
    view.gpu && view.gpu.own ? severity("vram", view.vram) : 0)
}

// Output of run.sh programs. CPU comes in % of one core, memory in KiB.
function programs(text, cores) {
  var out = { cpu: [], mem: [], gpu: [] }
  String(text || "").slice(0, 16384).split("\n").forEach(function(line) {
    var m = line.match(/^(?:(pc|pm) )?(\d+(?:\.\d+)?) (?:(\d+) )?(\S.*)$/)
    if (!m) return
    var list = m[1] === "pc" ? out.cpu : (m[1] === "pm" ? out.mem : out.gpu)
    if (m[1] && !m[3] || list.length >= 5) return
    var value = m[1] === "pc" ? number(m[2]) / Math.max(1, cores) : number(m[2]) * 1024
    list.push({ name: (!m[1] && m[3] ? m[3] + " " : "") + m[4].slice(0, 40), count: m[1] ? number(m[3]) : 1, value: value })
  })
  return out
}

function hosts(text) {
  return String(text || "").split("\n").filter(isHost).slice(0, 32)
}
function isHost(name) { return typeof name === "string" && /^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$/.test(name) }

// The "machines" setting against what ~/.ssh/config has: a list, or "all".
function chosen(setting, known) {
  if (setting === "all") return known
  if (!setting || typeof setting !== "object") return []
  return known.filter(function(h) { return Array.prototype.indexOf.call(setting, h) >= 0 })
}

function remember(history, view, size) {
  var h = history || { cpu: [], ram: [], vram: [], busy: [] }
  function add(list, value) { return list.concat([value]).slice(-size) }
  return { cpu: add(h.cpu, view.cpu), ram: add(h.ram, view.ram), vram: add(h.vram, view.vram), busy: add(h.busy, view.disk.busy) }
}

function withKey(map, key, value) {
  var out = {}
  for (var k in map) out[k] = map[k]
  out[key] = value
  return out
}
