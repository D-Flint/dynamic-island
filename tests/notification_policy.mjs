// Exercises the notification service's installed supporting modules (DND quiet
// policy, exceptions, and persistence redaction). These belong to the
// user-owned daemon clone, rather than this repository snapshot.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import vm from "node:vm";

// Load QML-style JS modules into an isolated VM context after stripping QML directives.
const base = join(homedir(), ".config/omarchy/plugins/d-flint.notifications");
function load(name, imports = {}) {
  const context = vm.createContext(imports);
  const source = readFileSync(join(base, name + ".js"), "utf8")
    .replace(/^\.(?:pragma|import) .*$/gm, "");
  vm.runInContext(source, context, { filename: name + ".js" });
  return context;
}
const Security = load("Security");
const Markup = load("Markup", { Security });
const Detect = load("Detect", { Security });
const Store = load("Store", { Security, Markup, Detect });
const Delivery = load("Delivery", { Security });

// Verify DND quiet reasons, bypass exceptions (notify-send, actions, OTP codes), and ephemerality.
assert.equal(Delivery.quietReason({app: "Chat", urgency: 1}, false), "");
assert.equal(Delivery.quietReason({app: "Chat", urgency: 1}, true), "silenced");
assert.equal(Delivery.quietReason({app: "Chat", urgency: 2}, true), "silenced");
assert.equal(Delivery.quietReason({app: "notify-send", urgency: 2}, true), "");
assert.equal(Delivery.quietReason({app: "omarchy-action", urgency: 1}, true), "");
assert.equal(Delivery.quietReason({app: "Chat", code: "123456"}, true), "");
assert.equal(Delivery.isEphemeral({app: "Chat", transient: true}), true);
assert.equal(Delivery.isEphemeral({app: "Chat", transient: false}), false);

// Verify persisted records redact verification codes, HTML-entity secrets, and image paths.
const secret = Store.sanitiseForPersistence({key: "safe-key", app: "Chat", summary: "Your verification code is 123456", body: "Use code 123456", code: "123456", image: "/tmp/picture.png"});
assert.equal(secret.key, "safe-key");
assert.equal(secret.summary, "Verification notification");
assert.equal(secret.bodyLine, "[redacted]");
assert(!JSON.stringify(secret).includes("123456"));
assert.equal(secret.image, "");
const legacySecret = Store.sanitiseForPersistence({key: "legacy", summary: "Your verification code", rawBody: "<b>code</b> &#49;&#50;&#51;&#52;&#53;&#54;"});
assert.equal(legacySecret.summary, "Verification notification");
assert(!JSON.stringify(legacySecret).includes("123456"));
const ordinary = Store.sanitiseForPersistence({key: "ordinary", app: "Build", summary: "Build passed", body: "All tests completed"});
assert.equal(ordinary.summary, "Build passed");
assert.equal(ordinary.app, "Build");
assert.equal(ordinary.image, "");
console.log("PASS: installed notification DND policy, exceptions and persistence redaction");
