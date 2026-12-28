import test from "node:test";
import assert from "node:assert/strict";
import { productName, productText } from "./product-name.mjs";
import { setMessages, translate } from "./message-catalog.mjs";
import { localizeBackendMessage } from "./backend-message.mjs";

test("the desktop name and localized short name appear consistently", () => {
  assert.equal(productName, "Claude C++");
  assert.equal(productText("Claude-Cage · Claude Cage · Cage"), "Claude C++ · Claude C++ · C++");
  assert.equal(productText("打开 Cage，再返回Cage。"), "打开 C++，再返回C++。");
  assert.equal(productText("Cage가 · Cage-ka · Cage-kaaga"), "C++가 · C++-ka · C++-kaaga");
  assert.equal(productText("Cage. Claude C++"), "C++. Claude C++");
  assert.equal(localizeBackendMessage("Cage 已锁定，请先登录"), "C++ 已锁定，请先登录");
});

test("product copy leaves paths, protocol names, links and user data intact", () => {
  for (const value of ["~/.claude-cage/config.json", "C:\\ProgramData\\Cage Remote\\config.json",
    "https://github.com/Lee-xeo/Claude-Cage", "Cage.exe", "CageData", "CageMobile/1", "X-Cage-Connection",
    "Cage-Remote", "ssh cage@example.org", "/tmp/Cage", "Cage/settings"]) {
    assert.equal(productText(value), value);
  }
  assert.equal(translate("欢迎 {0} 使用 Cage", "Cage"), "欢迎 Cage 使用 C++");
});

test("lookup and dynamic error matching use original keys before branding", t => {
  t.after(() => setMessages({}));
  setMessages({
    "注册 Cage 账户": "Créer un compte Cage",
    "Cage 无法保留此连接设置：{0}": "Cage cannot keep {0}.",
  });
  assert.equal(translate("注册 Cage 账户"), "Créer un compte C++");
  assert.equal(localizeBackendMessage("Cage 无法保留此连接设置：identityfile"), "C++ cannot keep identityfile.");
});
