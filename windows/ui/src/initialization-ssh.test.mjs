import assert from "node:assert/strict";
import test from "node:test";
import { connectSetupSSH, preferSSH, sameSSHRoute } from "./initialization-ssh.mjs";

const empty = { sources: [], selected: "", active: false };
const manual = {
  type: "ssh", name: "SSH VPS", server: "test.example", port: "22",
  username: "test", password: "example-only", sshAuth: "password", hostKey: "",
};
const tr = text => text;

test("only a new environment without sources defaults to SSH", () => {
  assert.equal(preferSSH({}, {}, empty, {}), true);
  for (const [initial, status, proxy, install] of [
    [{ prepared: true }, {}, empty], [{ started: true }, {}, empty],
    [{}, { ready: true }, empty], [{}, { vm_running: true }, empty],
    [{}, { job: { running: true } }, empty], [{}, { job: { setup_progress: {} } }, empty],
    [{}, {}, empty, { pending: { system: "debian-13" } }],
    [{}, {}, { sources: [{ id: "existing", nodes: [] }] }],
    [{}, {}, { ...empty, selected: "old" }], [{}, {}, { ...empty, active: true }],
    [{}, {}, null], [{}, {}, {}],
  ]) assert.equal(preferSSH(initial, status, proxy, install), false);
});

test("changed endpoint requires a new confirmation before sending credentials", async () => {
  const session = { pin: { server: manual.server, port: 22, key: "pin" } };
  for (const change of [{ port: "2222" }, { server: "second.example" }]) {
    let prompts = 0;
    const result = await connectSetupSSH({ ...manual, ...change }, session, {
      tr, mutate: assert.fail,
      request: async (path, body) => {
        assert.equal(path, "/proxy/ssh-host-key");
        assert.deepEqual(Object.keys(body).sort(), ["port", "server"]);
        return { host_key: "ssh-ed25519 example", fingerprint: "SHA256:example" };
      },
      confirmKey: () => { prompts++; return false; },
    });
    assert.equal(result, null);
    assert.equal(prompts, 1);
    assert.equal(session.pin.key, "pin");
    assert.ok(!JSON.stringify(session).includes(manual.password));
  }
});

test("retry never replaces a different or independently updated source", async () => {
  const session = { source: { id: "s", updated: "before", node: "n" } };
  const source = { id: "s", updated_at: "before", nodes: [{ id: "n" }] };
  for (const change of [{ id: "other" }, { remote: true }, { updated_at: "after" }, { nodes: [{ id: "other" }] }]) {
    await assert.rejects(connectSetupSSH({ ...manual, hostKey: "pin" }, session, {
      tr, request: async () => ({ sources: [{ ...source, ...change }] }), mutate: assert.fail,
    }), /代理配置已变化/);
  }
});

test("a probe result cannot be reused after an exit or revision change", async () => {
  const source = { id: "s", nodes: [{ id: "n", type: "ssh", name: manual.name }] };
  const applied = { sources: [source], active: true, running: true, selected: "n", revision: "1" };
  const route = { node: "n", revision: "1" };
  assert.ok(sameSSHRoute(applied, route));
  for (const change of [{ selected: "other" }, { revision: "2" }, { active: false }, { running: false }]) {
    const reads = [empty, { sources: [source] }, applied, { ...applied, ...change }];
    await assert.rejects(connectSetupSSH({ ...manual, hostKey: "pin" }, {}, {
      tr, mutate: async () => {}, onProbe: actual => assert.deepEqual(actual, route),
      request: async path => path === "/proxy" ? reads.shift() :
        path === "/settings/probe" ? { ip: "192.0.2.1" } : {},
    }), /代理配置已变化/);
  }
});
