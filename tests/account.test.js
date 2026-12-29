const test = require("node:test")
const assert = require("node:assert")
const fs = require("node:fs")
const os = require("node:os")
const path = require("node:path")
const { execFileSync } = require("node:child_process")

function run(accounts, unit = "/nonexistent") {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "pangolin-test-"))
  fs.mkdirSync(path.join(home, ".config/pangolin"), { recursive: true })
  fs.mkdirSync(path.join(home, "bin"))
  fs.writeFileSync(path.join(home, "bin/pangolin"), "#!/bin/sh\n", { mode: 0o755 })
  if (accounts) fs.writeFileSync(path.join(home, ".config/pangolin/accounts.json"), JSON.stringify(accounts))
  const out = execFileSync("sh", [path.join(__dirname, "..", "account.sh")],
    { env: { HOME: home, PATH: home + "/bin:/usr/bin", PANGOLIN_UNIT: unit }, encoding: "utf8" })
  fs.rmSync(home, { recursive: true })
  return out
}

test("finds the account despite the lowercased key, without secrets", () => {
  const out = run({ activeuserid: "AbC1", accounts: { abc1: { email: "a@example.com", orgId: "o", sessionToken: "s3cret", olmCredentials: { secret: "s3cret" } } } })
  assert.match(out, /^ok\n.*a@example\.com/)
  assert.doesNotMatch(out, /s3cret/)
})

test("no file or no active account is signed out", () => {
  assert.equal(run(null).trim(), "ok")
  assert.equal(run({ activeuserid: "", accounts: {} }).trim(), "ok")
})

test("reports whether the passwordless service is installed", () => {
  assert.match(run(null, __filename), /^service\n/)
})

test("only a plain account file of a sane size is read", () => {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "pangolin-test-"))
  const dir = path.join(home, ".config/pangolin")
  const file = path.join(dir, "accounts.json")
  const env = { HOME: home, PATH: home + ":/usr/bin", PANGOLIN_UNIT: "/nonexistent" }
  fs.mkdirSync(dir, { recursive: true })
  fs.writeFileSync(path.join(home, "pangolin"), "#!/bin/sh\n", { mode: 0o755 })
  const read = script => execFileSync("sh", [path.join(__dirname, "..", script)],
    { env, encoding: "utf8", timeout: 5000 }).trim()
  const json = JSON.stringify({ activeuserid: "a", accounts: { a: { email: "a@example.com", host: "h.invalid", orgId: "o", sessionToken: "t" } } })
  const refused = () => [read("account.sh"), read("resources.sh")]

  execFileSync("mkfifo", [file])
  assert.deepEqual(refused(), ["ok", "error account"], "pipe")
  fs.rmSync(file)
  fs.writeFileSync(path.join(dir, "real.json"), json)
  fs.symlinkSync("real.json", file)
  assert.deepEqual(refused(), ["ok", "error account"], "link")
  fs.rmSync(file)
  fs.writeFileSync(file, json + " ".repeat(1 << 20))
  assert.deepEqual(refused(), ["ok", "error account"], "oversized")
  fs.writeFileSync(file, json.replace("a@example.com", "x".repeat(5000)))
  assert.ok(read("account.sh").length < 300, "long field is cut")
  fs.rmSync(home, { recursive: true })
})

test("a line break cannot smuggle settings into curl's config", () => {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "pangolin-test-"))
  fs.mkdirSync(path.join(home, ".config/pangolin"), { recursive: true })
  fs.writeFileSync(path.join(home, "curl"), "#!/bin/sh\ncat >> \"$HOME/sent\"\n", { mode: 0o755 })
  for (const field of ["host", "orgId", "sessionToken"]) {
    const account = { host: "h.invalid", orgId: "o", sessionToken: "t" }
    account[field] += "\nurl = \"https://elsewhere.invalid\""
    fs.writeFileSync(path.join(home, ".config/pangolin/accounts.json"),
      JSON.stringify({ activeuserid: "a", accounts: { a: account } }))
    const out = execFileSync("sh", [path.join(__dirname, "..", "resources.sh")],
      { env: { HOME: home, PATH: home + ":/usr/bin" }, encoding: "utf8" })
    assert.match(out, /^error (account|insecure)\n$/, field)
    assert.equal(fs.existsSync(path.join(home, "sent")), false, field)
  }
  fs.rmSync(home, { recursive: true })
})
