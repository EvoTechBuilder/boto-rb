import { test } from "node:test";
import assert from "node:assert/strict";
import { createNavigation, shouldIntercept } from "../../../assets/boto-web/dom/navigation.js";

const location = new URL("https://app.test/pedidos/1");

// A link as the DOM gives it: href and the attribute checks shouldIntercept uses.
function link(href, attrs = {}) {
  return {
    href: new URL(href, location.href).href,
    getAttribute: (name) => attrs[name] ?? null,
    hasAttribute: (name) => name in attrs,
  };
}

const click = (overrides = {}) => ({ button: 0, metaKey: false, ctrlKey: false, shiftKey: false, altKey: false, defaultPrevented: false, ...overrides });

test("a plain click on an internal link is intercepted", () => {
  assert.equal(shouldIntercept(link("/pedidos/2"), click(), location), true);
  assert.equal(shouldIntercept(link("/pedidos/2", { target: "_self" }), click(), location), true);
  assert.equal(shouldIntercept(link("/pedidos/2?page=2"), click(), location), true);
});

test("modifiers, other buttons and a prevented click are left to the browser", () => {
  for (const event of [
    click({ button: 1 }),
    click({ metaKey: true }),
    click({ ctrlKey: true }),
    click({ shiftKey: true }),
    click({ altKey: true }),
    click({ defaultPrevented: true }),
  ]) {
    assert.equal(shouldIntercept(link("/pedidos/2"), event, location), false);
  }
});

test("target, download, data-reload and rel=external are left to the browser", () => {
  assert.equal(shouldIntercept(link("/pedidos/2", { target: "_blank" }), click(), location), false);
  assert.equal(shouldIntercept(link("/pedidos/2", { download: "" }), click(), location), false);
  assert.equal(shouldIntercept(link("/pedidos/2", { "data-reload": "" }), click(), location), false);
  assert.equal(shouldIntercept(link("/pedidos/2", { rel: "nofollow external" }), click(), location), false);
});

test("another origin, mailto and other protocols are left to the browser", () => {
  assert.equal(shouldIntercept(link("https://outro.test/pedidos"), click(), location), false);
  assert.equal(shouldIntercept(link("mailto:loja@loja.test"), click(), location), false);
  assert.equal(shouldIntercept(link("javascript:void(0)"), click(), location), false);
});

test("a fragment on the same page is left to the browser, a fragment on another page is not", () => {
  assert.equal(shouldIntercept(link("/pedidos/1#itens"), click(), location), false);
  assert.equal(shouldIntercept(link("#topo"), click(), location), false);
  assert.equal(shouldIntercept(link("/pedidos/2#itens"), click(), location), true);
});

test("popstate fetches the page only when the path changed", async () => {
  const fetched = [];
  const assigned = [];
  const listeners = {};
  const env = {
    location: Object.assign(new URL("https://app.test/pedidos/1"), { assign: (url) => assigned.push(url) }),
    document: { addEventListener: (type, fn) => (listeners[`doc:${type}`] = fn) },
    addEventListener: (type, fn) => (listeners[type] = fn),
    fetch: async (url) => {
      fetched.push(url);
      return { url, headers: new Map([["content-type", "application/json"]]), text: async () => "" };
    },
  };
  createNavigation({ runtime: { start: async () => {} }, env }).listen();

  env.location.href = "https://app.test/pedidos/1#itens";
  listeners.popstate();
  await Promise.resolve();
  assert.deepEqual(fetched, []);

  env.location.href = "https://app.test/pedidos/2";
  listeners.popstate();
  await new Promise((resolve) => setImmediate(resolve));
  assert.deepEqual(fetched, ["https://app.test/pedidos/2"]);
  assert.deepEqual(assigned, ["https://app.test/pedidos/2"]);
});

test("a navigation takes the layout's components out before the morph and starts the new page after it", async () => {
  const log = [];
  const element = (name) => ({ remove: () => log.push(`remove:${name}`) });
  // The new page has an empty body, so the morph has nothing to place: only the order of the steps is under test.
  const newDocument = { title: "Pedidos 2", body: { innerHTML: "" } };
  const body = {
    childNodes: [],
    firstChild: null,
    querySelectorAll: () => [],
    ownerDocument: { createElement: () => ({ content: { childNodes: [] }, set innerHTML(_html) {} }) },
  };
  const env = {
    location: new URL("https://app.test/pedidos/1"),
    history: { pushState: () => {}, replaceState: () => {} },
    scrollTo: () => {},
    DOMParser: class {
      parseFromString() {
        return newDocument;
      }
    },
    fetch: async () => ({ headers: new Map([["content-type", "text/html"]]), text: async () => "<body></body>" }),
    document: {
      body,
      title: "",
      querySelector: (selector) => (selector === "boto-view" ? element("view") : null),
      querySelectorAll: (selector) => {
        assert.equal(selector, "[data-layout][data-component]");
        return [element("theme"), element("current-user")];
      },
    },
  };
  const runtime = { start: async (doc) => log.push(`start:${doc === env.document ? "live" : "other"}`) };

  await createNavigation({ runtime, env }).navigate("https://app.test/pedidos/2", "push");

  assert.deepEqual(log, ["remove:view", "remove:theme", "remove:current-user", "start:live"]);
});
