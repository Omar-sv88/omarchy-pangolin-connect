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
