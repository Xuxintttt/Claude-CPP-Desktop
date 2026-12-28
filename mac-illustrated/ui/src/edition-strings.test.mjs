import test from "node:test";
import assert from "node:assert/strict";
import { editionCaption } from "./edition-strings.mjs";
import { formatMessage } from "./message-catalog.mjs";

test("illustrated captions localize without changing an account or a path", () => {
  for (const value of ["Cage", "/Users/Cage/Claude Cage", "https://github.com/Lee-xeo/Claude-Cage", "my Cage project"]) {
    assert.equal(editionCaption("unknown user data", value), value);
    assert.equal(formatMessage(editionCaption("Cage 代理核心操作失败（{0}）", "Cage 代理核心操作失败（{0}）"),value), "Claude C++ 代理核心操作失败（" + value + "）");
  }
});
test("the app name and original-project credits remain distinct", () => {
  assert.equal(editionCaption("关于 Cage","À propos de Cage"),"À propos de Claude C++");
  assert.equal(editionCaption("Cage 官方中继","Cage 官方中继"),"Cage 官方中继");
  assert.equal(editionCaption("基于 Claude Cage v0.2.8 的独立定制版","基于 Claude Cage v0.2.8 的独立定制版"),"基于 Claude Cage v0.2.8 的独立定制版");
});
