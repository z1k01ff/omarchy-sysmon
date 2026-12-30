// node --test test/
import { test } from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const source = readFileSync(new URL("../Model.js", import.meta.url), "utf8").replace(".pragma library", "")
const M = new Function(source + "; return { reading, severity, worst, programs, hosts, chosen, remember }")()

const line = JSON.stringify({
  cpu: 12.6, cores: [10, 250, -3, "x"], load: [1, 2, 3], temp: 50,
  mem: { total: 1000, used: 850, cache: 10, swapTotal: 0, swapUsed: 0 },
  disk: { total: 1000, used: 890, free: 110, busy: 3, read: 1, write: 2 },
  gpu: { own: true, used: 5, total: 10, load: 1, temp: 2 }, chassis: "laptop"
})

test("a reading gets shares, bytes and a kind", () => {
  const v = M.reading(line)
  assert.deepEqual([v.cpu, v.ram, v.vram, v.space, v.kind], [13, 85, 50, 89, "laptop"])
  assert.equal(v.mem.total, 1024000)
  assert.deepEqual(v.cores, [10, 100, 0, 0])
})

test("anything that isn't a reading is dropped", () => {
  for (const bad of ["", "Welcome to Ubuntu", "{", "{}", "null", "[1]", "{" + "a".repeat(20000), undefined])
    assert.equal(M.reading(bad), null)
})

test("markup in place of a number or a kind never gets through", () => {
  const v = M.reading(line.replace("12.6", '"<img src=x>"').replace('"laptop"', '"<b>x</b>"'))
  assert.equal(v.cpu, 0)
  assert.equal(v.kind, "server")
})

test("no graphics card", () => {
  const v = M.reading(line.replace(/"gpu":\{[^}]*\}/, '"gpu":null'))
  assert.equal(v.gpu, null)
  assert.equal(M.worst(v), 1)
})

test("severity follows the limits", () => {
  assert.deepEqual([M.severity("cpu", 84), M.severity("cpu", 85), M.severity("space", 85), M.severity("space", 95)], [0, 2, 1, 2])
})

test("programs of all three kinds", () => {
  const p = M.programs("pc 50.0 2 x y\npm 9 1 z\n300 chrome\n12 7 zip\nnoise\npc 1 bad", 10)
  assert.deepEqual(p.cpu, [{ name: "x y", count: 2, value: 5 }])
  assert.deepEqual(p.mem, [{ name: "z", count: 1, value: 9216 }])
  assert.deepEqual(p.gpu.map(g => g.name), ["chrome", "7 zip"])
})

test("host names that could be options or markup are refused", () => {
  assert.deepEqual(M.hosts("web-1\n-oProxyCommand=x\n<b>\na b\ndb.local\n"), ["web-1", "db.local"])
})

test("the machines setting", () => {
  const known = ["a", "b", "c"]
  assert.deepEqual(M.chosen("all", known), known)
  assert.deepEqual(M.chosen(["c", "a", "gone"], known), ["a", "c"])
  assert.deepEqual(M.chosen(undefined, known), [])
  assert.deepEqual(M.chosen("a", known), [])
})

test("history keeps its length", () => {
  let h
  for (let i = 0; i < 5; i++) h = M.remember(h, M.reading(line), 3)
  assert.deepEqual(h.cpu, [13, 13, 13])
})
