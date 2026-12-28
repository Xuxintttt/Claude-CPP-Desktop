// Exercise both sidebar states against the isolated local workbench fixture.
import assert from "node:assert/strict";
import { mkdir } from "node:fs/promises";
import path from "node:path";
import { createWorkbench } from "./workbench-fixture.mjs";

const evidence = process.env.CAGE_BRAND_EVIDENCE;
if (evidence) await mkdir(evidence, {recursive: true});
const {browser, page, errors} = await createWorkbench({
  viewport: {width: 1280, height: 810},
  deviceScaleFactor: Number(process.env.CAGE_TEST_DPR || 1),
  clientContext: {mode: "local", connection_id: "local", client_platform: "windows", server_platform: "windows", connection: {state: "disconnected"}},
  beforeNavigate: async (page, state) => {
    await page.route("**/api/vault", route => route.fulfill({json: {entries: [], blocked: []}}));
    await page.route("**/approvals/events", route => route.fulfill({contentType: "text/event-stream", body: ": fixture\n\n"}));
    page.on("console", message => {
      if (message.type() === "error") console.error(message.text().slice(0, 400));
    });
    const workspace = state.settings.workspace;
    state.status.project_groups = [{workspace, name: "示例项目", folders: [workspace]}];
    state.status.guest_system = "debian-13";
  },
});
const button = name => page.getByRole("button", {name, exact: true});
const screenshot = async (name, clip) => {
  if (!evidence) return;
  await page.evaluate(() => document.fonts.ready.then(() => undefined));
  await page.screenshot({path: path.join(evidence, name + ".png"), animations: "disabled", clip});
};
const visibleCopy = async () => {
  const copy = await page.evaluate(() => [
    document.body.innerText,
    ...Array.from(document.querySelectorAll("[aria-label],[title],[alt],[placeholder]"))
      .filter(element => element.getClientRects().length)
      .flatMap(element => ["aria-label","title","alt","placeholder"].map(name => element.getAttribute(name))),
  ].filter(Boolean).join("\n"));
  assert.doesNotMatch(copy, /\bCage\b/);
};
const checkImage = async locator => {
  await locator.waitFor();
  const image = await locator.evaluate(async img => {
    await img.decode();
    return {src: img.currentSrc, width: img.naturalWidth, height: img.naturalHeight,
      visible: img.checkVisibility({checkOpacity: true, checkVisibilityCSS: true}), box: img.getBoundingClientRect().width};
  });
  assert.ok(image.visible && image.box >= 16 && image.width === 160 && image.height === 160);
  return image.src;
};
try {
  page.setDefaultTimeout(10000);
  assert.equal(await page.title(), "Claude C++");
  assert.equal(await button("Claude C++").innerText(), "Claude C++");
  const mark = page.locator(".sidebar-brand .studio-brand-mark");
  const source = await checkImage(mark);
  await visibleCopy();
  await button("启动 C++ 环境").click();
  const network = page.locator("footer.status-bar").getByText("外网已放行", {exact: true});
  await network.waitFor();
  await visibleCopy();
  await screenshot("workbench");
  await screenshot("top-left", {x: 0, y: 0, width: 232, height: 60});
  await button("打开 Claude Desktop").click();
  await button("收起侧栏").click();
  const reveal = page.locator("footer.status-bar").getByRole("button", {name: "展开侧栏", exact: true});
  assert.equal(await checkImage(reveal.locator("img")), source);
  const icon = await reveal.boundingBox(), status = await network.boundingBox();
  assert.ok(icon.x + icon.width <= status.x && Math.abs((icon.y + icon.height / 2) - (status.y + status.height / 2)) < 3);
  assert.equal(await reveal.getAttribute("title"), "展开侧栏");
  await visibleCopy();
  await screenshot("collapsed");
  await screenshot("bottom-left", {x: 0, y: 758, width: 262, height: 52});
  await reveal.hover();
  assert.equal(await checkImage(reveal.locator("img")), source);
  await reveal.click();
  assert.equal(await checkImage(mark), source);
  await button("Claude C++").click();
  await button("设置").click();
  const settings = page.getByRole("navigation", {name: "设置分组"});
  // The portable Windows edition puts About in the native tray menu.
  const sections = settings.getByRole("button");
  await sections.first().waitFor();
  const names = await sections.allTextContents();
  assert.ok(names.includes("网络与代理") && names.includes("环境与恢复"));
  for (const name of names) {
    const tab = settings.getByRole("button", {name, exact: true});
    await tab.click();
    assert.equal(await tab.getAttribute("aria-current", {timeout: 2000}), "page");
    await page.evaluate(() => document.fonts.ready.then(() => undefined));
    if (name === "关于") {
      const about = page.locator(".about-brand");
      assert.equal(await about.innerText(), "Claude C++");
      assert.equal(await checkImage(about.locator("img")), source);
    }
    await visibleCopy();
  }
  assert.deepEqual(errors, []);
  console.log("PASS: desktop title, original icon, sidebar collapse/hover/reopen, network status and", names.length, "settings sections");
} catch (error) {
  await screenshot("brand-failure");
  throw error;
} finally {
  await browser.close();
}
