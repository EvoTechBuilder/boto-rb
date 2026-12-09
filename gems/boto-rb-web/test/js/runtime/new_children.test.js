import { test } from "node:test";
import assert from "node:assert/strict";
import { mountNewChildren } from "../../../assets/boto-web/runtime/component.js";
import { MemoryTransport } from "../../../assets/boto-web/net/transport.js";
import { browserInfo } from "../../../assets/boto-web/dom/browser.js";

const ANSWER = { v: 1, kind: "mounted", html: '<stock-badge data-snapshot="SNAP"></stock-badge>' };

// The template the runtime parses the answer with: its first element carries the snapshot and the content.
const fakeDocument = () => ({
  createElement: () => {
    const template = {
      content: null,
      set innerHTML(html) {
        template.content = { firstElementChild: { dataset: { snapshot: "SNAP" }, childNodes: [html] } };
      },
    };
    return template;
  },
});

// A component root with its children; the fake keeps only what the selector asks for (no snapshot yet).
function fakeParent(children = []) {
  const root = {
    dataset: { snapshot: "SNAP-VIEW" },
    parentElement: null,
    ownerDocument: fakeDocument(),
    hasAttribute: (name) => name === "data-component",
    closest: () => root,
    querySelectorAll: (selector) =>
      children.filter((el) => !selector.includes("not([data-snapshot])") || el.dataset.snapshot === undefined),
  };
  for (const el of children) el.parentElement ??= root;
  return root;
}

function shell({ parent = null, path, inputs = {}, snapshot }) {
  return {
    dataset: {
      component: "Painel::Components::StockBadge",
      path,
      inputs: JSON.stringify(inputs),
      ...(snapshot ? { snapshot } : {}),
    },
    parentElement: parent,
    isConnected: true,
    hasAttribute: (name) => name === "data-component",
    replaceChildren(...nodes) {
      this.children = nodes;
    },
  };
}

// The runtime's send and mount, with the real transport so the answer goes through parseResponse.
function fakeRuntime(transport) {
  const mounted = [];
  return {
    mounted,
    viewToken: () => "VIEW",
    send: (build) => transport.send(build()),
    mount: async (el) => {
      mounted.push(el);
    },
  };
}

test("a shell without a snapshot sends one mount with its path and inputs, then is filled in place and mounted", async () => {
  const sent = [];
  const transport = new MemoryTransport((envelope) => {
    sent.push(envelope);
    return ANSWER;
  });
  const runtime = fakeRuntime(transport);
  const el = shell({ path: "stock-badge:7", inputs: { product_id: 7, stock: 12 } });
  const root = fakeParent([el]);

  await mountNewChildren(root, runtime);

  assert.deepEqual(sent, [
    { v: 1, kind: "mount", view: "VIEW", path: ["stock-badge:7"], changed: {}, inputs: { product_id: 7, stock: 12 }, browser: browserInfo() },
  ]);
  assert.equal(el.dataset.snapshot, "SNAP");
  assert.deepEqual(el.children, [ANSWER.html]);
  assert.deepEqual(runtime.mounted, [el]);
});

test("a child that already has a snapshot sends no mount", async () => {
  const sent = [];
  const transport = new MemoryTransport((envelope) => {
    sent.push(envelope);
    return ANSWER;
  });
  const runtime = fakeRuntime(transport);
  const root = fakeParent([shell({ path: "stock-badge:7", snapshot: "SNAP-CHILD" })]);

  await mountNewChildren(root, runtime);

  assert.equal(sent.length, 0);
  assert.deepEqual(runtime.mounted, []);
});

test("two morphs in a row do not ask for the same shell twice", async () => {
  const sent = [];
  const transport = new MemoryTransport((envelope) => {
    sent.push(envelope);
    return ANSWER;
  });
  const runtime = fakeRuntime(transport);
  const root = fakeParent([shell({ path: "stock-badge:7" })]);

  const first = mountNewChildren(root, runtime);
  const second = mountNewChildren(root, runtime);
  await Promise.all([first, second]);

  assert.equal(sent.length, 1);
  assert.equal(runtime.mounted.length, 1);
});

test("a grandchild is not asked by the grandparent", async () => {
  const sent = [];
  const transport = new MemoryTransport((envelope) => {
    sent.push(envelope);
    return ANSWER;
  });
  const runtime = fakeRuntime(transport);
  // A mounted child (with its snapshot) whose own render holds the grandchild shell.
  const child = {
    dataset: { path: "card:1", snapshot: "SNAP-CHILD" },
    hasAttribute: (name) => name === "data-component",
    closest: () => child,
  };
  const grandchild = shell({ parent: child, path: "stock-badge:7" });
  const root = fakeParent([child, grandchild]);

  await mountNewChildren(root, runtime);

  assert.equal(sent.length, 0);
  assert.equal(grandchild.isConnected, true);
});
