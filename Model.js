.pragma library

var SOCKETS = ["/var/run/olm.sock", "/run/pangolin-client/olm.sock"]
var LIMIT = 200

function clip(value, max) {
  return String(value === undefined || value === null ? "" : value).replace(/[\u0000-\u001f\u007f]/g, "").slice(0, max)
}

// Output of the status script: the socket that answered, then its JSON.
function parseStatus(output) {
  var down = { running: false, connected: false, socket: "", org: "", sites: [], error: "" }
  var cut = String(output || "").indexOf("\n")
  if (cut < 0) return down
  var socket = output.slice(0, cut)
  if (SOCKETS.indexOf(socket) < 0) return down
  var data
  try { data = JSON.parse(output.slice(cut + 1)) } catch (e) { return down }
  if (!data || typeof data !== "object" || data.terminated) return down
  var sites = []
  var peers = data.peers || {}
  for (var key in peers) {
    var p = peers[key]
    if (!p || sites.length >= LIMIT) continue
    sites.push({
      id: Number(p.siteId) || 0,
      name: clip(p.name, 80),
      connected: p.connected === true,
      relay: p.isRelay === true,
      local: p.isLocal === true,
      rttMs: Math.max(0, Math.round((Number(p.rtt) || 0) / 1e6)),
      address: clip(p.peerAddress, 64)
    })
  }
  sites.sort(function(a, b) { return a.id - b.id })
  return {
    running: true,
    connected: data.connected === true,
    socket: socket,
    org: clip(data.orgId, 80),
    sites: sites,
    error: data.error ? clip(data.error.message, 200) : ""
  }
}

// Output of account.sh: see its header.
function parseAccount(output) {
  var result = { installed: false, service: false, loggedIn: false, email: "", org: "" }
  var lines = String(output || "").trim().split("\n")
  if (lines[0] === "service") { result.service = true; lines.shift() }
  if (lines[0] !== "ok") return result
  result.installed = true
  try {
    var data = JSON.parse(lines.slice(1).join("\n"))
    result.loggedIn = true
    result.email = clip(data.email, 120)
    result.org = clip(data.orgId, 80)
  } catch (e) {}
  return result
}

// Output of resources.sh: "ok", the resources and the sites as one JSON line
// each, or "error <reason>".
function parseResources(output) {
  var result = { error: "", items: [], addresses: {} }
  var text = String(output || "")
  var cut = text.indexOf("\n")
  var head = (cut < 0 ? text : text.slice(0, cut)).trim()
  if (head !== "ok") {
    result.error = clip(head.replace(/^error /, ""), 20) || "network"
    return result
  }
  var lines = text.slice(cut + 1).split("\n")
  var data
  try { data = JSON.parse(lines[0]) } catch (e) { data = null }
  // Listing sites needs a permission not every user has; go without then.
  try {
    var sites = JSON.parse(lines[1])
    for (var j = 0; j < sites.length && j < LIMIT; j++) {
      var ip = String(sites[j].address || "").split("/")[0]
      if (/^[0-9a-fA-F.:]{2,45}$/.test(ip)) result.addresses[Number(sites[j].siteId)] = ip
    }
  } catch (e) {}
  if (!(data instanceof Array)) { result.error = "format"; return result }
  for (var i = 0; i < data.length && result.items.length < 500; i++) {
    var r = data[i]
    // Exit nodes have their own entry in the panel.
    if (!r || r.enabled === false || r.mode === "gateway") continue
    var copy = clip(r.accessCopyValue, 300)
    var url = clip(r.accessUrl, 300)
    result.items.push({
      isPublic: r.resourceType === "public",
      name: clip(r.name, 80),
      copy: copy,
      url: /^https?:\/\/[^\s"'<>]+$/.test(url) ? url : ""
    })
  }
  return result
}
