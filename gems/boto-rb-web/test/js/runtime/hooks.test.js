import assert from "node:assert/strict";
import { test } from "node:test";
import { createHooks, diffHooks, hookName } from "../../../assets/boto-web/runtime/hooks.js";

// A fake hook element: ownerOf reads closest(), and sync reads isConnected.
const hookEl = (name, { id = name, owner = null, connected = true } = {}) => ({
  id,
  dataset: { hook: name },
  isConnected: connected,
  hasAttribute: () => false,
  closest: () => owner,
});

const page = (...elements) => ({ querySelectorAll: () => elements });

test("hookName gives the name of lowercase letters, digits, dash and underscore", () => {
  for (const name of ["chart", "chart-2", "a_b"]) assert.equal(hookName({ dataset: { hook: name } }), name);
});

test("hookName accepts a kit's hook as kit/name", () => {
  assert.equal(hookName({ dataset: { hook: "testkit/autosize" } }), "testkit/autosize");
});

test("hookName refuses any other name with a warning, and gives null without a hook", (t) => {
  const warn = t.mock.method(console, "warn", () => {});
  for (const name of ["Chart", "a b", "../x", "x/y/z", "x/", "/x", ""]) {
    assert.equal(hookName({ dataset: { hook: name } }), null);
  }
  assert.equal(warn.mock.callCount(), 7);

  assert.equal(hookName({ dataset: {} }), null);
  assert.equal(warn.mock.callCount(), 7);
});

test("diffHooks tells the elements that entered, stayed and left", () => {
  const [a, b, c] = [{ id: "a" }, { id: "b" }, { id: "c" }];
  assert.deepEqual(diffHooks([a, b], [b, c]), { mounted: [c], updated: [b], removed: [a] });
});

test("the module of a name loads once, however many elements use it", async () => {
  const loads = [];
  const hooks = createHooks({
    load: async (name) => {
      loads.push(name);
      return {};
    },
  });
  await hooks.sync(page(hookEl("chart", { id: 1 }), hookEl("chart", { id: 2 })), { owner: null, update: false });
  await hooks.sync(page(hookEl("chart", { id: 3 })), { owner: null, update: false });

  assert.deepEqual(loads, ["chart"]);
});

test("mounted on the first sync, updated on an owner's morph, removed when it leaves the DOM", async () => {
  const log = [];
  const module = {
    mounted: (el) => log.push(["mounted", el.id]),
    updated: (el) => log.push(["updated", el.id]),
    removed: (el) => log.push(["removed", el.id]),
  };
  const hooks = createHooks({ load: async () => module });
  const el = hookEl("chart", { id: "a" });
  const root = page(el);

  await hooks.sync(root, { owner: null, update: false });
  await hooks.sync(root, { owner: null, update: false });
  await hooks.sync(root, { owner: null, update: true });
  el.isConnected = false;
  await hooks.sync(root, { owner: null, update: true });

  assert.deepEqual(log, [
    ["mounted", "a"],
    ["updated", "a"],
    ["removed", "a"],
  ]);
});

test("a module with only some of the methods is fine", async () => {
  const hooks = createHooks({ load: async () => ({ mounted() {} }) });
  await hooks.sync(page(hookEl("chart")), { owner: null, update: true });
  await hooks.sync(page(hookEl("chart")), { owner: null, update: true });
});

test("a name that does not match is not loaded", async (t) => {
  t.mock.method(console, "warn", () => {});
  const loads = [];
  const hooks = createHooks({
    load: async (name) => {
      loads.push(name);
      return {};
    },
  });
  await hooks.sync(page(hookEl("Chart")), { owner: null, update: false });

  assert.deepEqual(loads, []);
});

test("a hook inside a component is left to the component's own sync", async () => {
  const loads = [];
  const hooks = createHooks({
    load: async (name) => {
      loads.push(name);
      return {};
    },
  });
  await hooks.sync(page(hookEl("chart", { owner: {} })), { owner: null, update: true });

  assert.deepEqual(loads, []);
});
