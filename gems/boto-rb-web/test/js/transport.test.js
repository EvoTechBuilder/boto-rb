import { test } from "node:test";
import assert from "node:assert/strict";
import { ProtocolError, actionEnvelope } from "../../assets/boto-web/protocol.js";
import { HttpTransport, MemoryTransport } from "../../assets/boto-web/transport.js";
import { liveRefresh } from "../../assets/boto-web/live.js";

const envelope = actionEnvelope({
  view: "view-1",
  path: ["cart"],
  component: "cart-1",
  changed: { coupon: "BLACK10" },
  action: "apply_coupon",
});

test("action returns states and events", async () => {
  const transport = new MemoryTransport(async (sent) => {
    assert.equal(sent.action, "apply_coupon");
    return {
      v: 1,
      kind: "result",
      view: "view-2",
      component: "cart-2",
      states: { discount: "10.0" },
      events: [{ name: "coupon_applied", data: { code: "BLACK10" } }],
    };
  });

  const result = await transport.send(envelope);

  assert.deepEqual(result.states, { discount: "10.0" });
  assert.deepEqual(result.events, [{ name: "coupon_applied", data: { code: "BLACK10" } }]);
});

test("a 422 error becomes a ProtocolError with errors", async () => {
  const errors = [{ path: "coupon", message: "expired" }];
  const transport = new MemoryTransport(async () => ({
    v: 1,
    kind: "error",
    status: 422,
    reason: "invalid_input",
    errors,
  }));

  await assert.rejects(transport.send(envelope), (error) => {
    assert.ok(error instanceof ProtocolError);
    assert.equal(error.status, 422);
    assert.equal(error.reason, "invalid_input");
    assert.deepEqual(error.errors, errors);
    return true;
  });
});

test("v other than 1 becomes unsupported_version", async () => {
  const transport = new MemoryTransport(async () => ({ v: 2, kind: "result" }));

  await assert.rejects(transport.send(envelope), (error) => {
    assert.ok(error instanceof ProtocolError);
    assert.equal(error.reason, "unsupported_version");
    return true;
  });
});

test("push reaches only the subscriber of the same snapshot", () => {
  const transport = new MemoryTransport(async () => ({ v: 1, kind: "result" }));
  const received = [];
  transport.subscribe("view-1", (event) => received.push(event));

  transport.push("view-1", { channel: "orders:1", name: "updated" });
  transport.push("view-2", { channel: "orders:2", name: "updated" });

  assert.deepEqual(received, [{ channel: "orders:1", name: "updated" }]);
});

test("liveRefresh with three events in a row calls onRefresh once", async () => {
  const transport = new MemoryTransport(async () => ({ v: 1, kind: "result" }));
  let refreshes = 0;
  const stop = liveRefresh(transport, "view-1", () => refreshes++, { delay: 10 });

  transport.push("view-1", { channel: "orders:1", name: "updated" });
  transport.push("view-1", { channel: "orders:1", name: "updated" });
  transport.push("view-1", { channel: "orders:1", name: "updated" });
  await new Promise((resolve) => setTimeout(resolve, 40));

  assert.equal(refreshes, 1);
  stop();
});

test("HttpTransport sends the JSON envelope to /_boto/web", async () => {
  const calls = [];
  const fakeFetch = async (url, options) => {
    calls.push({ url, options });
    return { json: async () => ({ v: 1, kind: "result", states: {} }) };
  };
  const transport = new HttpTransport({ base: "/app", fetch: fakeFetch });

  const result = await transport.send(envelope);

  assert.equal(calls.length, 1);
  assert.equal(calls[0].url, "/app/_boto/web");
  assert.equal(calls[0].options.method, "POST");
  assert.deepEqual(calls[0].options.headers, {
    "content-type": "application/json",
    accept: "application/json",
  });
  assert.deepEqual(JSON.parse(calls[0].options.body), envelope);
  assert.deepEqual(result.states, {});
});

test("HttpTransport subscribe opens the SSE of the snapshot and delivers channel and name", () => {
  const sources = [];
  class FakeEventSource {
    constructor(url) {
      this.url = url;
      this.listeners = {};
      this.closed = false;
      sources.push(this);
    }
    addEventListener(name, listener) {
      this.listeners[name] = listener;
    }
    close() {
      this.closed = true;
    }
  }
  const transport = new HttpTransport({ EventSource: FakeEventSource });
  const received = [];
  const unsubscribe = transport.subscribe("v/1", (event) => received.push(event));

  const [source] = sources;
  assert.equal(source.url, "/_boto/web/events?view=v%2F1");
  source.listeners.message({ type: "message", data: '{"channel":"orders:1","name":"orders"}' });
  assert.deepEqual(received, [{ channel: "orders:1", name: "orders" }]);

  unsubscribe();
  assert.equal(source.closed, true);
});
