import { test } from "node:test";
import assert from "node:assert/strict";
import { cookieArea, restoreStores, saveStores } from "../../../assets/boto-web/runtime/store.js";
import { createScope } from "../../../assets/boto-web/runtime/scope.js";

// A Map-backed storage, as the browser's Storage reads and writes it.
const fakeArea = (entries = {}) => {
  const map = new Map(Object.entries(entries));
  return { getItem: (key) => (map.has(key) ? map.get(key) : null), setItem: (key, value) => map.set(key, value), map };
};

const stores = {
  open: { store: "local", key: "boto:Shop::Index:open" },
  filter: { store: "session", key: "boto:Shop::Index:filter" },
};
const types = { open: "boolean", filter: "string", qty: "integer" };

const scopeWith = (state) => createScope({ module: { types }, payload: { s: state } });

test("a stored value is restored into the scope, from the area of its store", () => {
  const scope = scopeWith({ open: true, filter: "" });
  const areas = { local: fakeArea({ "boto:Shop::Index:open": "false" }), session: fakeArea({ "boto:Shop::Index:filter": '"shoes"' }) };

  restoreStores(stores, types, scope, areas);

  assert.equal(scope.$.open, false);
  assert.equal(scope.$.filter, "shoes");
  assert.deepEqual(scope.changed(), { open: false, filter: "shoes" });
});

test("a stored value that does not fit its type leaves the state at its value", () => {
  const scope = scopeWith({ open: true, filter: "" });
  const areas = { local: fakeArea({ "boto:Shop::Index:open": '"yes"' }), session: fakeArea({ "boto:Shop::Index:filter": "7" }) };

  restoreStores(stores, types, scope, areas);

  assert.equal(scope.$.open, true);
  assert.equal(scope.$.filter, "");
  assert.deepEqual(scope.changed(), {});
});

test("a value that is not JSON, or a storage that throws, is skipped", () => {
  const scope = scopeWith({ open: true, filter: "" });
  const broken = { getItem: () => { throw new Error("denied"); } };
  const areas = { local: fakeArea({ "boto:Shop::Index:open": "{oops" }), session: broken };

  restoreStores(stores, types, scope, areas);

  assert.equal(scope.$.open, true);
  assert.equal(scope.$.filter, "");
});

test("a change is saved under its key, in the area of its store", () => {
  const scope = scopeWith({ open: true, filter: "" });
  const areas = { local: fakeArea(), session: fakeArea() };

  scope.$.open = false;
  saveStores(stores, types, scope, areas);

  assert.equal(areas.local.map.get("boto:Shop::Index:open"), "false");
  assert.equal(areas.session.map.get("boto:Shop::Index:filter"), '""');
});

test("a storage that refuses the write keeps the value in the scope", () => {
  const scope = scopeWith({ open: true, filter: "" });
  const full = { setItem: () => { throw new Error("quota"); } };

  saveStores(stores, types, scope, { local: full, session: fakeArea() });

  assert.equal(scope.$.open, true);
});

// A document that keeps the last cookie assigned, as the browser's document.cookie setter does for one cookie.
const fakeDoc = () => ({ cookie: "" });

test("a cookie state is written as the raw string, encoded, for a year, readable by the server", () => {
  const doc = fakeDoc();
  const areas = { cookie: cookieArea(doc, { protocol: "http:" }) };
  const cookieStores = { theme: { store: "cookie", key: "boto_shop_theme_theme" } };
  const scope = createScope({ module: { types: { theme: "string" } }, payload: { s: { theme: "light" } } });

  scope.$.theme = "dark mode;x";
  saveStores(cookieStores, { theme: "string" }, scope, areas);

  assert.equal(doc.cookie, "boto_shop_theme_theme=dark%20mode%3Bx; path=/; max-age=31536000; SameSite=Lax");
});

test("a cookie over https is Secure", () => {
  const doc = fakeDoc();
  cookieArea(doc, { protocol: "https:" }).setItem("lang", '"pt"');

  assert.equal(doc.cookie, "lang=pt; path=/; max-age=31536000; SameSite=Lax; Secure");
});

test("a cookie state set to null expires its cookie", () => {
  const doc = fakeDoc();
  cookieArea(doc, { protocol: "http:" }).setItem("lang", "null");

  assert.equal(doc.cookie, "lang=; path=/; max-age=0");
});

test("a cookie is not restored on mount: the server read it on this request", () => {
  const scope = createScope({ module: { types: { theme: "string" } }, payload: { s: { theme: "dark" } } });
  restoreStores({ theme: { store: "cookie", key: "lang" } }, { theme: "string" }, scope,
    { cookie: cookieArea(fakeDoc(), { protocol: "http:" }) });

  assert.equal(scope.$.theme, "dark");
  assert.deepEqual(scope.changed(), {});
});
