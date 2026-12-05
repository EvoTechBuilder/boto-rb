import assert from "node:assert/strict";
import { test } from "node:test";
import { appBase } from "../../../assets/boto-web/net/base.js";
import { componentUrl } from "../../../assets/boto-web/runtime/runtime.js";
import { hookUrl } from "../../../assets/boto-web/runtime/hooks.js";

const MODULE = "https://painel.test/loja/boto-web/runtime/runtime.js";

test("the app base is the prefix the module is mounted under, empty at the root", () => {
  assert.equal(appBase("https://app.test/loja/boto-web/boot.js"), "/loja");
  assert.equal(appBase("https://app.test/boto-web/boot.js"), "");
  assert.equal(appBase("https://app.test/a/b/boto-web/boot.js"), "/a/b");
});

test("a component module is resolved next to the runtime, under the app's prefix", () => {
  assert.equal(
    componentUrl("WebAppProject::Components::Badge", MODULE),
    "https://painel.test/loja/boto-web/components/WebAppProject--Components--Badge.js",
  );
});

test("a hook module is resolved next to the runtime, under the app's prefix", () => {
  assert.equal(hookUrl("chart-view", MODULE), "https://painel.test/loja/boto-web/hooks/chart-view.js");
});
