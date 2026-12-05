import { test } from "node:test";
import assert from "node:assert/strict";
import { mountComponent, syncChildInputs } from "../../../assets/boto-web/runtime/component.js";
import { createRuntime } from "../../../assets/boto-web/runtime/runtime.js";
import { MemoryTransport } from "../../../assets/boto-web/net/transport.js";
import { refreshEnvelope } from "../../../assets/boto-web/net/protocol.js";

const module = { types: { id: "integer", label: "string" }, computeds: {}, handlers: {}, render: () => "" };
const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const token = (payload) => `${Buffer.from(JSON.stringify(payload)).toString("base64url")}.signature`;

// A component root: the minimum of the DOM the mount touches, with no children and no parent component.
function fakeRoot(inputs) {
  return {
    dataset: { snapshot: token({ c: "Item", i: inputs, s: {}, t: 1 }) },
    ownerDocument: { createElement: () => ({ content: { childNodes: [] }, set innerHTML(_html) {} }) },
    childNodes: [],
    hasAttribute: () => false,
    closest: () => null,
    querySelectorAll: () => [],
    addEventListener() {},
  };
}

function recordingRuntime() {
  const sent = [];
  const transport = new MemoryTransport((envelope) => {
    sent.push(envelope);
    return { v: 1, kind: "result", view: "VIEW", states: {}, events: [], blocks: {} };
  });
  const runtime = createRuntime({ transport });
  runtime.setViewToken("VIEW");
  return { runtime, sent };
}

test("a burst of input changes under 100 ms sends one refresh with the last inputs", async () => {
  const { runtime, sent } = recordingRuntime();
  const child = mountComponent(fakeRoot({ id: 1, label: "a" }), { module, runtime });

  child.setInputs({ id: 2 });
  child.setInputs({ id: 3 });
  child.setInputs({ id: 4 });
  await wait(150);

  assert.equal(sent.length, 1);
  assert.equal(sent[0].kind, "refresh");
  assert.deepEqual(sent[0].inputs, { id: 4, label: "a" });
  assert.equal(child.scope.$.id, 4);
});

test("an input set to the value it already has sends no refresh", async () => {
  const { runtime, sent } = recordingRuntime();
  const child = mountComponent(fakeRoot({ id: 1, label: "a" }), { module, runtime });

  child.setInputs({ id: 1 });
  await wait(150);

  assert.equal(sent.length, 0);
});

test("the parent's render hands each direct child its data-inputs, and not a grandchild's", () => {
  const applied = [];
  const root = fakeRoot({});
  const child = {
    hasAttribute: (name) => name === "data-component",
    parentElement: root,
    closest: () => child,
    dataset: { inputs: '{"id":7}' },
  };
  const grandchild = {
    hasAttribute: (name) => name === "data-component",
    parentElement: child,
    closest: () => grandchild,
    dataset: { inputs: '{"id":8}' },
  };
  root.closest = () => root;
  root.querySelectorAll = () => [child, grandchild];
  const runtime = {
    componentOf: (el) => (el === child ? { setInputs: (values) => applied.push(values) } : undefined),
  };

  syncChildInputs(root, runtime);

  assert.deepEqual(applied, [{ id: 7 }]);
});

test("refresh carries inputs only when they are given", () => {
  const params = { view: "V", path: ["cart"], component: "C", changed: {} };

  assert.equal("inputs" in refreshEnvelope(params), false);
  assert.deepEqual(refreshEnvelope({ ...params, inputs: { id: 4 } }).inputs, { id: 4 });
});
