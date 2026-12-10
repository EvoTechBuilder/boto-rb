import { test } from "node:test";
import assert from "node:assert/strict";
import { pathOf } from "../../../assets/boto-web/runtime/component.js";
import { createRuntime } from "../../../assets/boto-web/runtime/runtime.js";
import { MemoryTransport } from "../../../assets/boto-web/net/transport.js";

// The DOM as ownerOf and pathOf read it: a component has data-component, a layout root also data-layout.
function element({ parent = null, path, layout = false }) {
  const attributes = ["data-component", ...(layout ? ["data-layout"] : [])];
  return {
    dataset: path ? { path } : {},
    parentElement: parent,
    hasAttribute: (name) => attributes.includes(name),
    // closest starts at the element itself, as the DOM does, and goes up to the first component.
    closest() {
      return closestComponent(this);
    },
  };
}

const closestComponent = (el) => {
  for (let node = el; node; node = node.parentElement) if (node.hasAttribute("data-component")) return node;
  return null;
};

const body = { dataset: {}, parentElement: null, hasAttribute: () => false, closest: () => null };

test("pathOf of a layout root starts with the layout segment", () => {
  const theme = element({ parent: body, path: "kitchen-theme:0", layout: true });

  assert.deepEqual(pathOf(theme), ["_layout", "kitchen-theme:0"]);
});

test("pathOf of a child of a layout component goes through the layout root", () => {
  const theme = element({ parent: body, path: "kitchen-theme:0", layout: true });
  const child = element({ parent: theme, path: "badge:0" });

  assert.deepEqual(pathOf(child), ["_layout", "kitchen-theme:0", "badge:0"]);
});

test("pathOf of a component of the view keeps its path without the layout segment", () => {
  const view = element({ parent: body });
  const child = element({ parent: view, path: "cart-item:1" });

  assert.deepEqual(pathOf(child), ["cart-item:1"]);
});

function fakeDocument({ view = null, layouts = [] }) {
  return {
    addEventListener() {},
    querySelector: (selector) => (selector === "boto-view[data-component]" ? view : null),
    querySelectorAll: (selector) => (selector === "[data-layout][data-component]" ? layouts : []),
  };
}

// The mount is replaced by a recorder: start only decides what to mount, in which order.
function recordingRuntime() {
  const mounted = [];
  const runtime = createRuntime({ transport: new MemoryTransport(() => null), hooks: { sync: async () => {} } });
  runtime.mount = async (el) => mounted.push(el);
  return { runtime, mounted };
}

test("start mounts the view and then the layout's components", async () => {
  const view = element({ parent: body });
  const theme = element({ parent: body, path: "kitchen-theme:0", layout: true });
  const { runtime, mounted } = recordingRuntime();

  await runtime.start(fakeDocument({ view, layouts: [theme] }));

  assert.deepEqual(mounted, [view, theme]);
});

test("start mounts the layout's components when the page has no view", async () => {
  const theme = element({ parent: body, path: "kitchen-theme:0", layout: true });
  const { runtime, mounted } = recordingRuntime();

  await runtime.start(fakeDocument({ layouts: [theme] }));

  assert.deepEqual(mounted, [theme]);
});

test("start with no view and no layout components mounts nothing", async () => {
  const { runtime, mounted } = recordingRuntime();

  await runtime.start(fakeDocument({}));

  assert.deepEqual(mounted, []);
});
