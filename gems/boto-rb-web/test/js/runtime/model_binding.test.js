import assert from "node:assert/strict";
import { test } from "node:test";
import { mountComponent } from "../../../assets/boto-web/runtime/component.js";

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

test("a child's model change sets the parent's state it is bound to", () => {
  const calls = [];
  const parent = {};
  const runtime = { hooks: { sync() {} }, componentOf: (el) => (el === parent ? parentWith(calls) : undefined) };
  const child = mountComponent(childRoot(parent, { model: "name", modelName: "value" }), { module, runtime });

  child.scope.$.value = "b";

  assert.deepEqual(calls, [["name", "b"]]);
});

test("the mount does not send the child's state back to the parent", () => {
  const calls = [];
  const parent = {};
  const runtime = { hooks: { sync() {} }, componentOf: (el) => (el === parent ? parentWith(calls) : undefined) };
  mountComponent(childRoot(parent, { model: "name", modelName: "value" }), { module, runtime });

  assert.deepEqual(calls, []);
});

test("a child without a model is not bound to any parent state", () => {
  const calls = [];
  const parent = {};
  const runtime = { hooks: { sync() {} }, componentOf: (el) => (el === parent ? parentWith(calls) : undefined) };
  const child = mountComponent(childRoot(parent, {}), { module, runtime });

  child.scope.$.value = "b";

  assert.deepEqual(calls, []);
});
