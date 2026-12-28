const test = require("node:test")
const assert = require("node:assert")
const fs = require("node:fs")
const path = require("node:path")

const source = fs.readFileSync(path.join(__dirname, "..", "Model.js"), "utf8").replace(".pragma library", "")
const Model = new Function(source + "; return { parseStatus, parseAccount, parseResources }")()

test("status: connected tunnel, sites sorted, rtt in ms", () => {
  const s = Model.parseStatus('/var/run/olm.sock\n' + JSON.stringify({ connected: true, orgId: "o", peers: {
    6: { siteId: 6, name: "b", connected: true, isRelay: true, rtt: 24759277 },
    1: { siteId: 1, name: "<img src=x>\n", connected: false } } }))
  assert.equal(s.connected, true)
  assert.deepEqual(s.sites.map(x => x.id), [1, 6])
  assert.equal(s.sites[1].rttMs, 25)
  assert.equal(s.sites[0].name, "<img src=x>")
})

test("status: nothing answering, garbage and unknown socket are down", () => {
  for (const out of ["", "/var/run/olm.sock\nnot json", '/tmp/x\n{"connected":true}', '/var/run/olm.sock\n{"terminated":true}'])
    assert.equal(Model.parseStatus(out).running, false, out)
})

test("account states", () => {
  assert.equal(Model.parseAccount("missing").installed, false)
  assert.equal(Model.parseAccount("ok").loggedIn, false)
  assert.equal(Model.parseAccount('service\nok\n{}').service, true)
  const a = Model.parseAccount('ok\n{"email":"a@example.com","orgId":"o"}')
  assert.deepEqual([a.service, a.loggedIn, a.org], [false, true, "o"])
})

test("resources: public and private; exit nodes and disabled skipped; only web urls open", () => {
  const r = Model.parseResources("ok\n" + JSON.stringify([
    { resourceType: "site", name: "nas", mode: "host", accessCopyValue: "nas.ssh", accessUrl: null, site: "home" },
    { resourceType: "public", name: "web", mode: "http", accessCopyValue: "https://a.example", accessUrl: "https://a.example" },
    { resourceType: "public", name: "bad", mode: "http", accessCopyValue: "x", accessUrl: "file:///etc/passwd" },
    { resourceType: "site", name: "exit", mode: "gateway" },
    { resourceType: "site", name: "off", mode: "host", enabled: false }]))
  assert.deepEqual(r.items.map(x => [x.name, x.isPublic, x.url]),
    [["nas", false, ""], ["web", true, "https://a.example"], ["bad", true, ""]])
})

test("resources: failures carry a reason", () => {
  assert.equal(Model.parseResources("error 401").error, "401")
  assert.equal(Model.parseResources("").error, "network")
  assert.equal(Model.parseResources("ok\nnope").error, "format")
})

test("resources: site addresses without the mask; missing list is fine", () => {
  const r = Model.parseResources('ok\n[]\n[{"siteId":3,"address":"192.0.2.3/24"},{"siteId":2,"address":null},{"siteId":4,"address":"<b>"}]')
  assert.deepEqual(r.addresses, { 3: "192.0.2.3" })
  assert.deepEqual(Model.parseResources("ok\n[]").addresses, {})
})
