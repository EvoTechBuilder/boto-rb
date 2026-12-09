import { test } from "node:test";
import assert from "node:assert/strict";
import { createRuntime } from "../../../assets/boto-web/runtime/runtime.js";
import { runAction, applyResponse } from "../../../assets/boto-web/runtime/component.js";
import { createScope } from "../../../assets/boto-web/runtime/scope.js";
import { MemoryTransport } from "../../../assets/boto-web/net/transport.js";
import { ProtocolError } from "../../../assets/boto-web/net/protocol.js";
import { browserInfo } from "../../../assets/boto-web/dom/browser.js";

const module = { types: { coupon: "string", total: "decimal" }, computeds: {}, handlers: {} };
const payload = { c: "Cart", i: {}, s: { coupon: null, total: "1.0" }, t: 1 };

// A view root: the minimum of the DOM the flow touches (dataset, blocks and events).
function fakeView(blocks = []) {
  const events = [];
  const root = {
    dataset: { snapshot: "VIEW-SNAPSHOT-OLD" },
    events,
    hasAttribute: (name) => name === "data-component",
    parentElement: null,
    querySelectorAll: () => blocks,
    dispatchEvent: (event) => events.push(event),
  };
  return root;
}

const result = (extra = {}) => ({ v: 1, kind: "result", view: "VIEW-NEW", states: {}, events: [], blocks: {}, ...extra });
const expired = () => ({ v: 1, kind: "error", status: 400, reason: "expired", errors: [] });

test("an action sends the view, the changed states and the action, then applies the answer", async () => {
  const sent = [];
  const transport = new MemoryTransport((envelope) => {
    sent.push(envelope);
    return result({ states: { coupon: "BLACK10", total: "9.0" } });
  });
  const runtime = createRuntime({ transport });
  runtime.setViewToken("VIEW-OLD");
  const root = fakeView();
  const scope = createScope({ module, payload });
  scope.$.coupon = "BLACK10";

  await runAction({ root, scope, runtime }, "apply_coupon", { code: "BLACK10" });

  assert.deepEqual(sent, [
    {
      v: 1,
      kind: "action",
      view: "VIEW-OLD",
      path: [],
      changed: { coupon: "BLACK10" },
      browser: browserInfo(),
      action: "apply_coupon",
      args: { code: "BLACK10" },
    },
  ]);
  assert.equal(runtime.viewToken(), "VIEW-NEW");
  assert.equal(scope.$.total.v, 90n);
  assert.deepEqual(scope.changed(), {});
  assert.equal(root.dataset.snapshot, "VIEW-SNAPSHOT-OLD");
});

test("the action is pending while the server answers", async () => {
  const scope = createScope({ module, payload });
  let during;
  const transport = new MemoryTransport(() => {
    during = scope.$.$pending("checkout");
    return result();
  });
  const runtime = createRuntime({ transport });

  await runAction({ root: fakeView(), scope, runtime }, "checkout", {});

  assert.equal(during, true);
  assert.equal(scope.$.$pending("checkout"), false);
});

test("two quick actions go one after the other, the second with the snapshot the first answer brought", async () => {
  const views = [];
  const transport = new MemoryTransport((envelope) => {
    views.push(envelope.view);
    return result({ view: `VIEW-${views.length}` });
  });
  const runtime = createRuntime({ transport });
  runtime.setViewToken("VIEW-OLD");
  const context = { root: fakeView(), scope: createScope({ module, payload }), runtime };

  await Promise.all([runAction(context, "add", { id: 1 }), runAction(context, "add", { id: 2 })]);

  assert.deepEqual(views, ["VIEW-OLD", "VIEW-1"]);
  assert.equal(runtime.viewToken(), "VIEW-2");
});

test("a failed action does not stop the next one", async () => {
  let calls = 0;
  const transport = new MemoryTransport(() => {
    calls += 1;
    if (calls === 1) throw new ProtocolError({ status: 422, reason: "invalid_input", errors: [] });
    return result();
  });
  const runtime = createRuntime({ transport });
  const context = { root: fakeView(), scope: createScope({ module, payload }), runtime };

  const [first, second] = await Promise.allSettled([runAction(context, "a", {}), runAction(context, "b", {})]);

  assert.equal(first.status, "rejected");
  assert.equal(second.status, "fulfilled");
});

test("an expired snapshot renews the view and repeats the envelope once, with the same changed", async () => {
  const sent = [];
  let answers = [expired(), result({ states: { coupon: "OK" } })];
  const transport = new MemoryTransport((envelope) => {
    sent.push(envelope);
    return answers.shift();
  });
  let fetches = 0;
  const runtime = createRuntime({
    transport,
    fetchSnapshots: async () => {
      fetches++;
      return { view: "VIEW-FRESH", components: {} };
    },
  });
  runtime.setViewToken("VIEW-STALE");
  const scope = createScope({ module, payload });
  scope.$.coupon = "TYPED";

  await runAction({ root: fakeView(), scope, runtime }, "apply_coupon", {});

  assert.equal(fetches, 1);
  assert.equal(sent.length, 2);
  assert.equal(sent[0].view, "VIEW-STALE");
  assert.equal(sent[1].view, "VIEW-FRESH");
  assert.deepEqual(sent[1].changed, { coupon: "TYPED" });
  assert.equal(scope.$.coupon, "OK");
});

test("a second expired answer propagates", async () => {
  const transport = new MemoryTransport(() => expired());
  const runtime = createRuntime({ transport, fetchSnapshots: async () => ({ view: "VIEW-FRESH", components: {} }) });
  const scope = createScope({ module, payload });

  await assert.rejects(runAction({ root: fakeView(), scope, runtime }, "apply_coupon", {}), (error) => {
    assert.ok(error instanceof ProtocolError);
    assert.equal(error.reason, "expired");
    return true;
  });
});

test("other errors propagate without fetching the page", async () => {
  const transport = new MemoryTransport(() => ({
    v: 1,
    kind: "error",
    status: 422,
    reason: "invalid_input",
    errors: [{ path: "coupon", message: "x" }],
  }));
  let fetched = false;
  const runtime = createRuntime({
    transport,
    fetchSnapshots: async () => {
      fetched = true;
      return { view: "x", components: {} };
    },
  });
  const scope = createScope({ module, payload });

  await assert.rejects(runAction({ root: fakeView(), scope, runtime }, "apply_coupon", {}), { reason: "invalid_input" });
  assert.equal(fetched, false);
});

test("the answer's events are dispatched on the component, with their data as detail", () => {
  const root = fakeView();
  const runtime = createRuntime({ transport: new MemoryTransport(() => result()) });
  const scope = createScope({ module, payload });

  applyResponse(result({ events: [{ name: "checked_out", data: { order_id: 7 } }] }), { root, scope, runtime });

  assert.equal(root.events.length, 1);
  assert.equal(root.events[0].type, "checked_out");
  assert.deepEqual(root.events[0].detail, { order_id: 7 });
  assert.equal(root.events[0].bubbles, true);
});

test("the answer's blocks replace the content of their server block", () => {
  const block = {
    dataset: { block: "b3" },
    innerHTML: "<p>antigo</p>",
    hasAttribute: () => false,
    querySelectorAll: () => [],
    closest: () => root,
  };
  const other = { ...block, dataset: { block: "b9" }, innerHTML: "<p>outro</p>" };
  const root = fakeView([block, other]);
  const runtime = createRuntime({ transport: new MemoryTransport(() => result()) });
  const scope = createScope({ module, payload });

  applyResponse(result({ states: {}, blocks: { b3: "<p>novo</p>" } }), { root, scope, runtime });

  assert.equal(block.innerHTML, "<p>novo</p>");
  assert.equal(other.innerHTML, "<p>outro</p>");
});

test("the answer's states are applied, and the sent changed value is settled", () => {
  const root = fakeView();
  const runtime = createRuntime({ transport: new MemoryTransport(() => result()) });
  const scope = createScope({ module, payload });
  scope.$.coupon = "MINE";

  applyResponse(result({ states: { coupon: "SERVER" } }), { root, scope, runtime }, { coupon: "MINE" });

  assert.equal(scope.$.coupon, "SERVER");
  assert.deepEqual(scope.changed(), {});
});
