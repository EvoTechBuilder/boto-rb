import assert from "node:assert/strict";
import { test } from "node:test";
import { mountComponent } from "../../../assets/boto-web/runtime/component.js";
import { createScope } from "../../../assets/boto-web/runtime/scope.js";

const module = { types: { value: "string" }, computeds: {}, handlers: {}, render: () => "" };
const token = (payload) => `${Buffer.from(JSON.stringify(payload)).toString("base64url")}.signature`;

// A child root bound to the parent's state "name" through its model "value"; the parent is the closest element.
function childRoot(parent, dataset) {
  return {
    dataset: { snapshot: token({ c: "Field", i: {}, s: { value: "a" }, t: 1 }), ...dataset },
    parentElement: parent,
    ownerDocument: { createElement: () => ({ content: { childNodes: [] }, set innerHTML(_html) {} }) },
    childNodes: [],
    hasAttribute: () => false,
    closest: () => parent,
    querySelectorAll: () => [],
    addEventListener() {},
  };
}

function parentWith(calls) {
  return { scope: { setModel: (name, value) => calls.push([name, value]) } };
}

// The child writes its parent in a microtask: the test waits for it.
const settled = () => new Promise((resolve) => setTimeout(resolve, 0));

test("a child's model change sets the parent's state it is bound to", async () => {
  const calls = [];
  const parent = {};
  const runtime = { hooks: { sync() {} }, componentOf: (el) => (el === parent ? parentWith(calls) : undefined) };
  const child = mountComponent(childRoot(parent, { model: "name", modelName: "value" }), { module, runtime });

  child.scope.$.value = "b";
  await settled();

  assert.deepEqual(calls, [["name", "b"]]);
});

test("the mount does not send the child's state back to the parent", async () => {
  const calls = [];
  const parent = {};
  const runtime = { hooks: { sync() {} }, componentOf: (el) => (el === parent ? parentWith(calls) : undefined) };
  mountComponent(childRoot(parent, { model: "name", modelName: "value" }), { module, runtime });
  await settled();

  assert.deepEqual(calls, []);
});

test("the parent's value reaches the child's model, and the echo goes back once for the parent to skip", async () => {
  const calls = [];
  const parent = {};
  const runtime = { hooks: { sync() {} }, componentOf: (el) => (el === parent ? parentWith(calls) : undefined), send: () => new Promise(() => {}) };
  const child = mountComponent(childRoot(parent, { model: "name", modelName: "value" }), { module, runtime });

  child.setInputs({ value: "c" });
  await settled();

  assert.equal(child.scope.$.value, "c");
  assert.deepEqual(calls, [["name", "c"]]);
});

test("a parent's value from the server is not overwritten by the child's older one", async () => {
  const parentScope = createScope({ module: { types: { name: "string" }, computeds: {} }, payload: { s: { name: "a" }, i: {} } });
  const parent = {};
  const runtime = { hooks: { sync() {} }, componentOf: (el) => (el === parent ? { scope: parentScope } : undefined) };
  mountComponent(childRoot(parent, { model: "name", modelName: "value" }), { module, runtime });

  parentScope.apply({ name: "c" });
  await settled();

  assert.equal(parentScope.$.name, "c");
});

test("a child without a model is not bound to any parent state", () => {
  const calls = [];
  const parent = {};
  const runtime = { hooks: { sync() {} }, componentOf: (el) => (el === parent ? parentWith(calls) : undefined) };
  const child = mountComponent(childRoot(parent, {}), { module, runtime });

  child.scope.$.value = "b";

  assert.deepEqual(calls, []);
});
