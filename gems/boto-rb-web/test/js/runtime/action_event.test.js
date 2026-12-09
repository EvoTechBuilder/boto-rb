import { test } from "node:test";
import assert from "node:assert/strict";
import { invokeHandler } from "../../../assets/boto-web/runtime/component.js";
import { createRuntime } from "../../../assets/boto-web/runtime/runtime.js";
import { createScope } from "../../../assets/boto-web/runtime/scope.js";
import { MemoryTransport } from "../../../assets/boto-web/net/transport.js";

// handler 1 declares the event (the compiled module marks it), handler 2 does not.
const module = {
  types: { coupon: "string" },
  computeds: {},
  handlers: {
    1: { action: "choose", args: () => ({}), event: true },
    2: { action: "reset", args: () => ({}) },
  },
};
const payload = { c: "Cart", i: {}, s: { coupon: null }, t: 1 };
const result = (extra = {}) => ({ v: 1, kind: "result", view: "VIEW", states: {}, events: [], blocks: {}, ...extra });
const root = { dataset: { snapshot: "SNAP" }, hasAttribute: (name) => name === "data-component", parentElement: null, querySelectorAll: () => [] };
const clickOn = (id) => ({
  type: "click", key: undefined, ctrlKey: false, shiftKey: true, altKey: false, metaKey: false, clientX: 5, clientY: 6, button: 0,
  target: { id, name: "", localName: "button", value: undefined, checked: undefined, dataset: { id: "3" } },
});

function contextWith(answer, { runCommands } = {}) {
  const sent = [];
  const transport = new MemoryTransport((envelope) => (sent.push(envelope), answer));
  const runtime = createRuntime({ transport, runCommands });
  runtime.setViewToken("VIEW");
  return { sent, context: { root, module, scope: createScope({ module, payload }), runtime } };
}

test("only an action that declares the event sends it, read from the DOM event", async () => {
  const { sent, context } = contextWith(result());

  await invokeHandler(context, { dataset: {} }, 1, clickOn("row-3"));
  await invokeHandler(context, { dataset: {} }, 2, clickOn("row-3"));

  assert.equal(sent[0].action, "choose");
  assert.equal(sent[0].event.type, "click");
  assert.equal(sent[0].event.shift, true);
  assert.equal(sent[0].event.target.id, "row-3");
  assert.deepEqual(sent[0].event.target.data, { id: "3" });
  assert.equal(sent[1].action, "reset");
  assert.equal("event" in sent[1], false);
});

test("the commands of an answer run after its states are applied", async () => {
  const seen = [];
  let scope;
  const answer = result({ states: { coupon: "BLACK10" }, browser: [["navigate", "/cart/done"]] });
  const { context } = contextWith(answer, {
    runCommands: (list) => seen.push({ list, coupon: scope.$.coupon }),
  });
  scope = context.scope;

  await invokeHandler(context, { dataset: {} }, 2, clickOn("x"));

  assert.deepEqual(seen, [{ list: [["navigate", "/cart/done"]], coupon: "BLACK10" }]);
});

test("an answer with no commands runs none", async () => {
  let ran = false;
  const { context } = contextWith(result(), { runCommands: () => (ran = true) });

  await invokeHandler(context, { dataset: {} }, 2, clickOn("x"));

  assert.equal(ran, false);
});
