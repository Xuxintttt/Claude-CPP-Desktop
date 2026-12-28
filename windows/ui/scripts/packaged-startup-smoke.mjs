import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { execFile } from "node:child_process";
import { promisify } from "node:util";
import { createRequire } from "node:module";

const run = promisify(execFile);
const target = process.argv[2];
assert.ok(path.isAbsolute(target || ""), "supply an absolute Cage.app or full Cage helper path");
const packaged = target.endsWith(".app");
const cage = packaged ? path.join(target, "Contents/Resources/cage") : target;
const evidence = process.env.CAGE_REMOTE_QA_DIR;
if (evidence) await fs.mkdir(evidence, { recursive: true });
const profile = await fs.mkdtemp(path.join(os.tmpdir(), "cage-packaged-"));
const env = { ...process.env, CLAUDE_CAGE_CONFIG: path.join(profile, "config.json") };
// Only the isolated desktop-owner run requests a trusted window ticket. The
// default browser run verifies the gateway denies access before forwarding.
const desktopOwner = process.env.CAGE_TEST_DESKTOP_OWNER === "1";
if (desktopOwner) env.CAGE_DESKTOP_OWNER_PID = String(process.pid);
else delete env.CAGE_DESKTOP_OWNER_PID;
const require = createRequire(import.meta.url);
const { chromium } = require(process.env.CAGE_PLAYWRIGHT_MODULE || "playwright");
let browser;
try {
  const { stdout } = await run(cage, ["desktop", "--json"], { env });
  const entry = JSON.parse(stdout);
  assert.equal(entry.status, "ready");
  const expectedVersion = process.env.CAGE_EXPECTED_VERSION?.trim() ||
    (await fs.readFile(new URL("../../VERSION", import.meta.url), "utf8")).trim();
  assert.equal(entry.controller.version, expectedVersion);
  browser = await chromium.launch({ headless: true, executablePath: process.env.CAGE_TEST_BROWSER_PATH });
  const page = await browser.newPage();
  const errors = [];
  page.on("pageerror", (error) => errors.push(error.message));
  await page.goto(entry.url);
  await page.getByRole("heading", { name: "注册 C++ 账户", exact: true }).waitFor();
  assert.equal(await page.title(), "Claude C++");
  assert.equal(await page.locator(".account-brand").innerText(), "Claude C++");
  const originalLogo = await page.locator(".account-brand img").evaluate(async img => {
    await img.decode();
    return {src: img.currentSrc, width: img.naturalWidth, height: img.naturalHeight};
  });
  assert.equal(originalLogo.width, 160);
  assert.equal(originalLogo.height, 160);
  assert.doesNotMatch(await page.locator("body").innerText(), /\bCage\b/);
  await page.getByLabel("用户名",{exact:true}).waitFor();
  const initial = await page.evaluate(async () => (await fetch("/api/client/local-status")).json());
  assert.ok(initial.known && initial.service_running && !initial.running, "opening the local home must not boot the VM");
  assert.equal(await page.getByRole("heading",{name:"选择工作环境"}).count(),0);
  if (evidence) await page.screenshot({ path:path.join(evidence,"desktop-first-open.png"), animations: "disabled" });
  const password = randomBytes(24).toString("base64url");
  await page.getByLabel("用户名",{exact:true}).fill("packaged_smoke");
  await page.getByLabel("设置密码",{exact:true}).fill(password);
  await page.getByLabel("确认密码",{exact:true}).fill(password);
  const statusResponse = page.waitForResponse((response) => response.url().endsWith("/api/status") && response.ok());
  await page.getByRole("button",{name:"创建本地账户",exact:true}).click();
  const recovery = page.getByRole("region", { name: "保存恢复密钥", exact: true });
  await recovery.getByRole("checkbox", { name: "我已安全保存完整恢复密钥" }).check();
  await recovery.getByRole("button", { name: "继续使用 C++", exact: true }).click();
  const status = await (await statusResponse).json();
  assert.equal(status.vm_running, false);
  await page.getByRole("heading", { name: "连接你的 SSH 服务器", exact: true }).waitFor();
  assert.equal(await page.locator(".initialization-brand strong").innerText(), "Claude C++");
  assert.equal(await page.locator(".initialization-brand img").evaluate(img => img.currentSrc), originalLogo.src);
  assert.doesNotMatch(await page.locator("body").innerText(), /\bCage\b/);
  assert.equal(await page.getByLabel("端口", { exact: true }).inputValue(), "22");
  assert.ok(await page.getByRole("button", { name: "连接并验证", exact: true }).isDisabled());
  // Exercise the packaged route with an invalid literal address. The backend
  // must reject it before DNS, dialing, or authentication.
  const rejection = await page.evaluate(async () => {
    const context = await (await fetch("/api/client/context")).json();
    if (context.mode !== "local" || !context.connection_id) throw new Error("expected local desktop context");
    const response = await fetch("/api/proxy/ssh-host-key", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Cage-Connection": context.connection_id, "X-Cage-Initiator": "setup" },
      body: JSON.stringify({ server: "127.0.0.1", port: 22 }),
    });
    return { status: response.status, message: (await response.text()).trim() };
  });
  assert.equal(rejection.status, desktopOwner ? 400 : 403);
  assert.match(rejection.message, desktopOwner ? /公网 IPv4/ : /本机 Cage 窗口/);
  if (evidence) await page.screenshot({ path: path.join(evidence, "initialization-ssh.png"), animations: "disabled" });
  const nav = page.getByRole("navigation", {name:"主导航"});
  assert.equal(await nav.count(), 0, "fresh profile must not mount workbench navigation");
  await page.getByRole("button",{name:"只连接 SSH 主机",exact:true}).click();
  await page.getByRole("complementary",{name:"SSH 主机"}).waitFor();
  if (evidence) await page.screenshot({ path:path.join(evidence,"local-ssh-sidebar.png"), animations: "disabled" });
  await page.getByRole("button",{name:"返回工作台侧栏"}).click();
  assert.equal(new URL(page.url()).hash, "", "launch ticket was not removed");
  await page.getByRole("button", { name: "其他代理方式", exact: true }).click();
  await page.getByRole("heading",{name:"连接你的网络代理",exact:true}).waitFor();
  assert.ok(await page.getByRole("button",{name:"下一步：系统与存储",exact:true}).isDisabled(), "proxy must be applied before storage setup");
  await page.getByText("添加来源", { exact: true }).first().waitFor();
  if(evidence) await page.screenshot({ path:path.join(evidence,"initialization-proxy.png"), animations: "disabled" });
  assert.deepEqual(errors, []);
  console.log(JSON.stringify({ checks: ["standalone initialization after account setup", "VM stopped throughout", "no workbench navigation before initialization", "SSH-first onboarding", desktopOwner ? "trusted desktop rejected loopback (400)" : "untrusted browser denied SSH key lookup (403)", "SSH-only alternative", "proxy required before installation", packaged ? "packaged helper bootstrap" : "development helper bootstrap", "real session and APIs", "embedded production UI loaded", "private profile onboarding", "launch ticket removed"], version: entry.controller.version }));
} finally {
  await browser?.close();
  await run(cage, ["prepare-update", "--json"], { env });
  await fs.rm(profile, { recursive: true, force: true });
  await fs.rm(profile + "-workspace", { recursive: true, force: true });
}
