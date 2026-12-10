import { test } from "node:test";
import assert from "node:assert/strict";
import { createLive, liveRefresh } from "../../../assets/boto-web/runtime/live.js";
import { MemoryTransport } from "../../../assets/boto-web/net/transport.js";

const DELAY = 10;
const wait = () => new Promise((resolve) => setTimeout(resolve, DELAY * 4));
const CHILD = ["boto-stock-badge:0"];

// Keeps what the stream asks for: the view, the children and the refreshes it makes.
function setup() {
  const transport = new MemoryTransport(async () => ({ v: 1, kind: "result" }));
  const refreshed = [];
  const stop = liveRefresh(transport, { view: "view-1", components: [{ path: CHILD, snapshot: "CHILD" }] },
    (path) => refreshed.push(path), { delay: DELAY });
  return { transport, refreshed, stop };
}

test("a message that names a child refreshes that child alone", async () => {
  const { transport, refreshed, stop } = setup();

  transport.push("view-1", { channel: "stock:1", paths: [CHILD], name: "updated" });
  await wait();

  assert.deepEqual(refreshed, [CHILD]);
  stop();
});

test("a message without paths refreshes the view", async () => {
  const { transport, refreshed, stop } = setup();

  transport.push("view-1", { channel: "product:1", name: "updated" });
  await wait();

  assert.deepEqual(refreshed, [[]]);
  stop();
});

test("a channel shared by the view and a child refreshes both", async () => {
  const { transport, refreshed, stop } = setup();

  transport.push("view-1", { channel: "stock:1", paths: [[], CHILD], name: "updated" });
  await wait();

  assert.deepEqual(refreshed.sort(), [[], CHILD].sort());
  stop();
});

test("a burst for one child refreshes it once, and stop cancels the pending refresh", async () => {
  const { transport, refreshed, stop } = setup();

  transport.push("view-1", { channel: "stock:1", paths: [CHILD], name: "updated" });
  transport.push("view-1", { channel: "stock:1", paths: [CHILD], name: "updated" });
  await wait();
  assert.deepEqual(refreshed, [CHILD]);

  transport.push("view-1", { channel: "stock:1", paths: [CHILD], name: "updated" });
  stop();
  await wait();
  assert.deepEqual(refreshed, [CHILD]);
});

test("the stream asks the transport for the view and its live children", () => {
  const asked = [];
  const transport = { subscribe: (view, handler, components) => asked.push({ view, components }) ?? (() => {}) };
  const components = [{ path: CHILD, snapshot: "CHILD" }];
  liveRefresh(transport, { view: "view-1", components }, () => {});

  assert.deepEqual(asked, [{ view: "view-1", components }]);
});

// A transport whose streams open when the test says: each subscribe is recorded with its open() and whether it stopped.
function gatedTransport() {
  const streams = [];
  return {
    streams,
    subscribe(view, handler) {
      let open;
      const stream = { view, handler, stopped: false };
      const unsubscribe = () => (stream.stopped = true);
      unsubscribe.opened = new Promise((resolve) => (open = resolve));
      stream.open = open;
      streams.push(stream);
      return unsubscribe;
    },
  };
}

test("a new request keeps the previous stream until the new one is open", async () => {
  const transport = gatedTransport();
  const refreshed = [];
  const live = createLive(transport, (path) => refreshed.push(path), { delay: DELAY });
  live.open({ view: "view-1" });
  live.open({ view: "view-2" });
  const [first, second] = transport.streams;

  first.handler({ channel: "orders" });
  await wait();
  assert.equal(first.stopped, false);
  assert.deepEqual(refreshed, [[]]);

  second.open();
  await wait();
  assert.equal(first.stopped, true);
  assert.equal(second.stopped, false);
  live.stop();
  assert.equal(second.stopped, true);
});

test("a refresh waiting its delay survives a new request", async () => {
  const transport = gatedTransport();
  const refreshed = [];
  const live = createLive(transport, (path) => refreshed.push(path), { delay: DELAY });
  live.open({ view: "view-1" });

  transport.streams[0].handler({ channel: "orders" });
  live.open({ view: "view-2" });
  transport.streams[1].open();
  await wait();

  assert.deepEqual(refreshed, [[]]);
  live.stop();
});

test("a transport without opened stops the previous stream at once", async () => {
  const stopped = [];
  const transport = { subscribe: (view) => () => stopped.push(view) };
  const live = createLive(transport, () => {});
  live.open({ view: "view-1" });
  live.open({ view: "view-2" });
  await Promise.resolve();

  assert.deepEqual(stopped, ["view-1"]);
  live.stop();
});
