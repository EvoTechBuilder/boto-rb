import { test } from "node:test";
import assert from "node:assert/strict";
import { ProtocolError, actionEnvelope } from "../../../assets/boto-web/net/protocol.js";
import { HttpTransport, MemoryTransport } from "../../../assets/boto-web/net/transport.js";
import { liveRefresh } from "../../../assets/boto-web/runtime/live.js";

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

test("liveRefresh with three events in a row refreshes the view once", async () => {
  const transport = new MemoryTransport(async () => ({ v: 1, kind: "result" }));
  const refreshed = [];
  const stop = liveRefresh(transport, { view: "view-1" }, (path) => refreshed.push(path), { delay: 10 });

  transport.push("view-1", { channel: "orders:1", name: "updated" });
  transport.push("view-1", { channel: "orders:1", name: "updated" });
  transport.push("view-1", { channel: "orders:1", name: "updated" });
  await new Promise((resolve) => setTimeout(resolve, 40));

  assert.deepEqual(refreshed, [[]]);
  stop();
});

test("HttpTransport subscribe sends the live children as JSON and keeps the paths of a frame", async () => {
  const calls = [];
  const fakeFetch = async (url, init) => {
    calls.push({ url, init });
    return new Response(liveBody('event: stock\ndata: {"channel":"stock:1","paths":[["boto-stock-badge:0"]]}\n\n'), {
      status: 200,
    });
  };
  const transport = new HttpTransport({ base: "/app", fetch: fakeFetch, timers: fakeClock() });
  const received = [];
  const children = [{ path: ["boto-stock-badge:0"], snapshot: "CHILD" }];
  const unsubscribe = transport.subscribe("v1", (event) => received.push(event), children);
  await new Promise((resolve) => setImmediate(resolve));

  const components = encodeURIComponent(JSON.stringify(children));
  assert.equal(calls[0].url, `/app/_boto/web/events?view=v1&components=${components}`);
  assert.deepEqual(received, [{ channel: "stock:1", paths: [["boto-stock-badge:0"]], name: "stock" }]);
  unsubscribe();
});

test("HttpTransport sends the JSON envelope to /_boto/web", async () => {
  const calls = [];
  const fakeFetch = async (url, options) => {
    calls.push({ url, options });
    return Response.json({ v: 1, kind: "result", states: {} });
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

// A stream that stays open, with the frames given now.
function liveBody(text) {
  const encoder = new TextEncoder();
  return new ReadableStream({
    start(controller) {
      controller.enqueue(encoder.encode(text));
    },
  });
}

// The clock is fake: the reconnect timers are kept, not run.
const fakeClock = () => {
  const timers = [];
  return {
    timers,
    setTimeout: (fn, ms) => timers.push({ fn, ms }),
    clearTimeout: () => {},
  };
};

test("HttpTransport subscribe opens the SSE of the snapshot and delivers channel and name", async () => {
  const calls = [];
  const fakeFetch = async (url, init) => {
    calls.push({ url, init });
    return new Response(liveBody('event: orders\ndata: {"channel":"orders:1"}\n\n'), { status: 200 });
  };
  const transport = new HttpTransport({ base: "/app", fetch: fakeFetch, timers: fakeClock() });
  const received = [];
  const unsubscribe = transport.subscribe("v/1", (event) => received.push(event));
  await new Promise((resolve) => setImmediate(resolve));

  assert.equal(calls[0].url, "/app/_boto/web/events?view=v%2F1");
  assert.equal(calls[0].init.headers.Accept, "text/event-stream");
  assert.deepEqual(received, [{ channel: "orders:1", name: "orders" }]);

  unsubscribe();
  assert.equal(calls[0].init.signal.aborted, true);
});

test("a frame whose data is not JSON is dropped and the stream goes on", async () => {
  const body = liveBody("event: orders\ndata: {oops\n\nevent: orders\ndata: {\"channel\":\"orders:2\"}\n\n");
  const transport = new HttpTransport({
    fetch: async () => new Response(body, { status: 200 }),
    timers: fakeClock(),
  });
  const received = [];
  const unsubscribe = transport.subscribe("v1", (event) => received.push(event));
  await new Promise((resolve) => setImmediate(resolve));

  assert.deepEqual(received, [{ channel: "orders:2", name: "orders" }]);
  unsubscribe();
});

test("send carries the CSRF token of the meta tag when there is one", async () => {
  const calls = [];
  const fakeFetch = async (url, options) => {
    calls.push(options);
    return Response.json({ v: 1, kind: "result", states: {} });
  };
  const transport = new HttpTransport({ fetch: fakeFetch, readCsrf: () => "token-123" });

  await transport.send(envelope);

  assert.equal(calls[0].headers["X-CSRF-Token"], "token-123");
});

test("send has no CSRF header without the meta tag", async () => {
  const calls = [];
  const fakeFetch = async (url, options) => {
    calls.push(options);
    return Response.json({ v: 1, kind: "result", states: {} });
  };
  const transport = new HttpTransport({ fetch: fakeFetch, readCsrf: () => undefined });

  await transport.send(envelope);

  assert.equal("X-CSRF-Token" in calls[0].headers, false);
});

test("subscribe's opened settles when the server takes the stream", async () => {
  const transport = new HttpTransport({ fetch: async () => new Response(liveBody(""), { status: 200 }), timers: fakeClock() });
  const unsubscribe = transport.subscribe("v1", () => {});

  await unsubscribe.opened;
  unsubscribe();
});

test("subscribe's opened settles when the stream stops before it opens", async () => {
  const transport = new HttpTransport({ fetch: () => new Promise(() => {}), timers: fakeClock() });
  const unsubscribe = transport.subscribe("v1", () => {});

  unsubscribe();
  await unsubscribe.opened;
});

// The page the browser is on: a navigation is recorded, not made.
function onPage(href, run) {
  const url = new URL(href);
  const navigations = [];
  const previous = globalThis.location;
  globalThis.location = {
    href,
    origin: url.origin,
    pathname: url.pathname,
    search: url.search,
    assign: (to) => navigations.push(String(to)),
  };
  return run(navigations).finally(() => {
    globalThis.location = previous;
  });
}

const unauthorized = (login) =>
  new Response(null, { status: 401, headers: login === undefined ? {} : { "X-Boto-Login": login } });

test("a 401 with X-Boto-Login goes to the login with the page as return_to, without the mount prefix", () =>
  onPage("https://app.test/app/cart?coupon=BLACK10", async (navigations) => {
    const transport = new HttpTransport({ base: "/app", fetch: async () => unauthorized("/app/login/google") });

    await assert.rejects(transport.send(envelope), (error) => error instanceof ProtocolError && error.reason === "login");

    assert.deepEqual(navigations, [
      "https://app.test/app/login/google?return_to=%2Fcart%3Fcoupon%3DBLACK10",
    ]);
  }));

test("a 401 without X-Boto-Login keeps today's behavior and does not navigate", () =>
  onPage("https://app.test/cart", async (navigations) => {
    const transport = new HttpTransport({ fetch: async () => unauthorized() });

    await assert.rejects(transport.send(envelope));

    assert.deepEqual(navigations, []);
  }));

for (const login of ["//evil.test/login", "/\\evil.test/login", "https://evil.test/login", "login"]) {
  test(`a 401 with the login ${login} is not followed`, () =>
    onPage("https://app.test/cart", async (navigations) => {
      const transport = new HttpTransport({ fetch: async () => unauthorized(login) });

      await assert.rejects(transport.send(envelope));

      assert.deepEqual(navigations, []);
    }));
}

test("a 401 on the stream goes to the login too", () =>
  onPage("https://app.test/app/cart", async (navigations) => {
    const transport = new HttpTransport({
      base: "/app",
      fetch: async () => unauthorized("/app/login"),
      timers: fakeClock(),
    });
    const unsubscribe = transport.subscribe("v1", () => {});

    await new Promise((resolve) => setImmediate(resolve));

    assert.deepEqual(navigations, ["https://app.test/app/login?return_to=%2Fcart"]);
    unsubscribe();
  }));

// A refusal of the server: the body is the error envelope, the headers are the ones the test gives.
const refusal = (headers = {}) => () =>
  new Response(JSON.stringify({ v: 1, kind: "error", status: 403, reason: "csrf" }), { status: 403, headers });

const SESSION = { "X-Boto-Csrf": "session" };

// The page that answers the refusal: reloads are counted, and the clock says how long ago the page was loaded.
async function onLoadedPage(sinceLoad, run) {
  const page = { reloads: 0 };
  const previous = { location: globalThis.location, performance: globalThis.performance };
  globalThis.location = {
    href: "https://app.test/tally",
    origin: "https://app.test",
    pathname: "/tally",
    reload: () => (page.reloads += 1),
  };
  Object.defineProperty(globalThis, "performance", { configurable: true, value: { now: () => sinceLoad } });
  try {
    await run(page);
  } finally {
    globalThis.location = previous.location;
    Object.defineProperty(globalThis, "performance", { configurable: true, value: previous.performance });
  }
}

const refusingTransport = (respond) => new HttpTransport({ base: "/app", fetch: async () => respond(), timers: fakeClock() });

test("a 403 with X-Boto-Csrf session reloads the page and the action fails as any refusal", () =>
  onLoadedPage(60_000, async (page) => {
    await assert.rejects(refusingTransport(refusal(SESSION)).send(envelope), ProtocolError);
    assert.equal(page.reloads, 1);
  }));

test("a page loaded 10 s ago or less does not reload, so a session that keeps no cookie cannot loop", () =>
  onLoadedPage(10_000, async (page) => {
    await assert.rejects(refusingTransport(refusal(SESSION)).send(envelope), ProtocolError);
    assert.equal(page.reloads, 0);
  }));

test("a 403 without the X-Boto-Csrf session header does not reload", () =>
  onLoadedPage(60_000, async (page) => {
    await assert.rejects(refusingTransport(refusal({ "X-Boto-Csrf": "other" })).send(envelope), ProtocolError);
    assert.equal(page.reloads, 0);
  }));
