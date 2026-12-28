// First-time SSH setup against isolated API fixtures. Never contact an SSH server or start a real VM.
import assert from "node:assert/strict";
import { createHash, generateKeyPairSync } from "node:crypto";
import fs from "node:fs/promises";
import { createWorkbench } from "./workbench-fixture.mjs";

const evidence = process.env.CAGE_INITIALIZATION_EVIDENCE;
if (evidence) await fs.mkdir(evidence, { recursive: true });
const server = "203.0.113.41", exit = "192.0.2.51", username = "fixture-user";
const hostBlob = Buffer.concat([Buffer.from("\0\0\0\x0bssh-ed25519\0\0\0\x20"), Buffer.alloc(32, 42)]);
const hostKey = "ssh-ed25519 " + hostBlob.toString("base64");
const fingerprint = "SHA256:" + createHash("sha256").update(hostBlob).digest("base64").replace(/=+$/, "");
const button = (page, name) => page.getByRole("button", { name, exact: true });
const heading = (page, name) => page.getByRole("heading", { name, exact: true });
const sshForm = page => page.locator("form.initialization-ssh");

async function capture(page, name, ready) {
  if (!evidence) return;
  await ready.waitFor();
  await page.evaluate(() => document.fonts.ready.then(() => undefined));
  await page.screenshot({
    path: evidence + "/" + name + ".png", fullPage: true, animations: "disabled",
    // Hide even the password length behind the fingerprint dialog.
    style: '.initialization-ssh input[type="password"] { -webkit-text-fill-color: transparent !important; color: transparent !important; }',
  });
}

async function firstRun(platform, probe) {
  const calls = [];
  const proxy = { active: false, running: false, revision: "", selected: "", sources: [], port: 17896, core_available: true };
  const f = await createWorkbench({
    initialization: { required: true, tracked: true, started: false },
    clientContext: { mode: "local", connection_id: "local", client_platform: platform, server_platform: platform },
    beforeNavigate: async (page, state) => {
      state.status.local_vm_storage = true;
      await page.route("**/api/environment/guest-systems", r => r.fulfill({ json: { fresh: true, available: false } }));
      await page.route("**/api/environment/storage", r => r.fulfill({ json: { directory: "/preview/ssh-state", has_environment: false } }));
      await page.route("**/api/host/debian-mirrors", r => r.fulfill({ json: { decided: true } }));
      await page.route("**/api/proxy", r => r.fulfill({ json: proxy }));
      for (const action of ["ssh-host-key", "import", "select", "refresh"]) {
        await page.route("**/api/proxy/" + action, r => {
          const body = r.request().postDataJSON();
          calls.push({ action, body });
          if (action === "ssh-host-key") return r.fulfill({ json: { host_key: hostKey, fingerprint } });
          if (action === "select") {
            Object.assign(proxy, { active: true, running: true, selected: body.node_id, route: [body.node_id] });
          } else {
            const { name, type } = JSON.parse(body.content).proxies[0];
            proxy.sources = [{ id: "source-1", name: "SSH VPS", remote: false, updated_at: new Date().toISOString(),
              nodes: [{ id: "ssh-1", name, type }] }];
          }
          proxy.revision = "rev-" + calls.length;
          state.status.job = { id: action + calls.length, kind: "proxy", running: false };
          return r.fulfill({ json: state.status.job });
        });
      }
      await page.route("**/api/settings/probe", r => {
        calls.push({ action: "probe", body: r.request().postDataJSON() });
        return probe(r);
      });
    },
  });
  f.page.setDefaultTimeout(10000);
  return { ...f, calls, actions: () => calls.map(c => c.action) };
}

async function fillLogin(page) {
  await heading(page, "连接你的 SSH 服务器").waitFor();
  const form = sshForm(page);
  assert.equal(await page.getByRole("region", { name: "环境存储目录" }).count(), 0);
  assert.equal(await form.getByLabel("端口", { exact: true }).inputValue(), "22");
  assert.ok(await form.getByRole("radio", { name: "密码", exact: true }).isChecked());
  const submit = button(form, "连接并验证");
  const address = form.getByLabel("服务器地址", { exact: true });
  await address.fill(server);
  await form.getByLabel("SSH 用户名", { exact: true }).fill(username);
  assert.ok(await submit.isDisabled(), "an empty password must not be accepted");
  await form.locator('[name="password"]').fill("fixture-secret");
  await address.fill("127.0.0.1");
  assert.ok(await submit.isDisabled(), "local listener addresses are not SSH endpoints");
  await address.fill(server);
  return submit;
}

// Declining the fingerprint must leave credentials unsent. A selected node
// alone cannot unlock setup while verification is still pending.
{
  let release;
  const held = new Promise(resolve => { release = resolve; });
  const f = await firstRun("windows", async r => {
    await held;
    return r.fulfill({ json: { ip: exit } });
  });
  const { page, state, calls, actions } = f;
  try {
    await heading(page, "连接你的 SSH 服务器").waitFor();
    await capture(page, "ssh-first", button(sshForm(page), "连接并验证"));
    const submit = await fillLogin(page);
    assert.deepEqual(actions(), []);
    await submit.click();
    const dialog = page.getByRole("dialog", { name: "核对服务器指纹", exact: true });
    await dialog.getByText(fingerprint, { exact: false }).waitFor();
    await capture(page, "ssh-fingerprint", button(dialog, "确认并连接"));
    assert.deepEqual(calls, [{ action: "ssh-host-key", body: { server, port: 22 } }]);
    await button(dialog, "取消").click();
    await dialog.waitFor({ state: "hidden" });
    assert.deepEqual(actions(), ["ssh-host-key"]);
    await sshForm(page).getByLabel("端口", { exact: true }).fill("2222");
    await submit.click();
    await dialog.getByText(server + ":2222", { exact: false }).waitFor();
    const probing = page.waitForRequest("**/api/settings/probe");
    await button(dialog, "确认并连接").click();
    await probing;
    assert.ok(await sshForm(page).isVisible());
    assert.equal(await button(page, "开始安装").count(), 0);
    release();
    await heading(page, "为 C++ 准备独立环境").waitFor();
    assert.deepEqual(actions(), ["ssh-host-key", "ssh-host-key", "import", "select", "probe"]);
    const node = JSON.parse(calls[2].body.content).proxies[0];
    assert.deepEqual(calls[1].body, { server, port: 2222 });
    assert.deepEqual(node, { name: "SSH VPS", type: "ssh", server, port: 2222, username, password: "fixture-secret", "host-key": [hostKey] });
    assert.equal(calls[3].body.node_id, "ssh-1");
    assert.equal(calls[4].body.workspace, state.settings.workspace);
    await page.getByText(exit, { exact: false }).first().waitFor();
    assert.equal(await sshForm(page).count(), 0);
    assert.ok(!state.initialization.started);
    await capture(page, "ssh-verified", button(page, "开始安装").and(page.locator(":enabled")));
    await button(page, "开始安装").click();
    await button(page, "进入工作台").waitFor();
    assert.equal(state.requests.filter(r => r.path === "/start").length, 1);
    assert.deepEqual(f.errors, []);
    console.log("PASS SSH setup with fingerprint cancellation, pinned password login, exit verification and explicit installation");
  } finally { release(); await f.browser.close(); }
}

// A failed exit check leaves an applied node behind. Retrying the same SSH
// server must update that source in place and reuse the confirmed host key.
{
  let fail = true;
  const f = await firstRun("linux", r => fail
    ? r.fulfill({ status: 400, contentType: "text/plain; charset=utf-8", body: "测试出口不可用" })
    : r.fulfill({ json: { ip: exit } }));
  const { page, calls, actions } = f;
  try {
    await page.setViewportSize({ width: 540, height: 720 });
    await heading(page, "连接你的 SSH 服务器").waitFor();
    await capture(page, "ssh-compact", button(sshForm(page), "连接并验证"));
    const submit = await fillLogin(page);
    await submit.click();
    await button(page, "确认并连接").click();
    await page.getByRole("alert").filter({ hasText: "测试出口不可用" }).first().waitFor();
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth > innerWidth), false);
    assert.equal(await button(page, "开始安装").count(), 0);
    assert.ok(!f.state.initialization.started);
    fail = false;
    await sshForm(page).locator('[name="password"]').fill("fixture-retry");
    await submit.click();
    await heading(page, "为 C++ 准备独立环境").waitFor();
    assert.deepEqual(actions(), ["ssh-host-key", "import", "select", "probe", "refresh", "probe"]);
    assert.equal(calls[4].body.id, "source-1");
    const node = JSON.parse(calls[4].body.content).proxies[0];
    assert.deepEqual(node["host-key"], [hostKey]);
    assert.equal(node.password, "fixture-retry");
    assert.deepEqual(f.errors, []);
    console.log("PASS failed SSH probe stays blocked, retry reuses one source and confirmed fingerprint");
  } finally { await f.browser.close(); }
}

// A manually pinned private-key login must omit the old password. Alternative
// methods remain available, but a failed route must not be treated as ready.
{
  const f = await firstRun("darwin", r => r.fulfill({
    status: 400, contentType: "text/plain; charset=utf-8", body: "测试认证失败",
  }));
  const { page, calls, actions } = f;
  try {
    const submit = await fillLogin(page);
    const form = sshForm(page);
    await form.getByRole("radio", { name: "私钥", exact: true }).check();
    assert.ok(await submit.isDisabled());
    const { privateKey } = generateKeyPairSync("ed25519", { privateKeyEncoding: { type: "pkcs8", format: "pem" } });
    await form.locator('[name="privateKey"]').fill(privateKey);
    await form.locator('[name="hostKey"]').fill(hostKey);
    await submit.click();
    await page.getByRole("alert").filter({ hasText: "测试认证失败" }).first().waitFor();
    assert.deepEqual(actions(), ["import", "select", "probe"]);
    const node = JSON.parse(calls[0].body.content).proxies[0];
    assert.equal("password" in node, false);
    assert.equal(node["private-key"].trim(), privateKey.trim());
    assert.deepEqual(node["host-key"], [hostKey]);
    await button(page, "其他代理方式").click();
    await heading(page, "连接你的网络代理").waitFor();
    await button(page, "应用代理").or(button(page, "重新应用")).first().waitFor();
    assert.ok(await button(page, "下一步：系统与存储").isDisabled());
    await button(page, "返回 SSH 快速配置").click();
    await heading(page, "连接你的 SSH 服务器").waitFor();
    assert.equal(f.state.requests.some(r => r.path === "/start"), false);
    assert.deepEqual(f.errors, []);
    console.log("PASS private-key login with a supplied host key and a safe return from alternative proxy setup");
  } finally { await f.browser.close(); }
}
