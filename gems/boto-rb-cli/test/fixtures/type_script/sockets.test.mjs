// Runs against the compiled sockets.ts (./out) by type_script_sockets_runtime_test.rb.
import { test as nodeTest } from "node:test";
import assert from "node:assert/strict";
import { openSocket, SocketError } from "./out/sockets.js";
import { recorded } from "./out/telemetry.js";

// A test that waits on a promise that never settles fails instead of hanging the run.
const test = (name, fn) =>
  nodeTest(name, { timeout: 2000 }, async () => {
    recorded.length = 0;
    await fn();
  });
const URL_HTTPS = "https://api.test/stream";
// "??>>" encodes to base64 with "+" and "=", so the subprotocol check sees the url-safe alphabet.
const TOKEN = "??>>";
const ENCODED = Buffer.from(TOKEN).toString("base64url");
const BEARER = { Authorization: `Bearer ${TOKEN}` };

const settle = async () => {
  for (let i = 0; i < 5; i++) await new Promise((resolve) => setImmediate(resolve));
};

function request(overrides = {}) {
  return { url: URL_HTTPS, headers: async () => BEARER, op: "ticks", ref: "pedidos", ...overrides };
}

// done rejects while the test is still waiting, so its rejection is handled from the start.
function start(...args) {
  const handle = openSocket(...args);
  handle.done.catch(() => {});
  return handle;
}

// Each fetch takes the next response; an Error is thrown as a network failure.
function fakeRuntime(responses = [], random = 0.5) {
  const queue = [...responses];
  const sockets = [];
  const fetches = [];
  const timers = [];
  class FakeWebSocket {
    constructor(url, protocols) {
      this.url = url;
      this.protocols = protocols;
      this.readyState = 0;
      this.sent = [];
      this.closes = [];
      sockets.push(this);
    }

    send(data) {
      this.sent.push(data);
    }

    close(code = 1000) {
      this.closes.push(code);
      this.readyState = 3;
    }
  }
  const runtime = {
    WebSocket: FakeWebSocket,
    fetch: async (url, init) => {
      fetches.push({ url, init });
      const next = queue.shift();
      if (next === undefined) throw new Error("unexpected fetch");
      if (next instanceof Error) throw next;
      return next;
    },
    random: () => random,
    setTimeout: (fn, ms) => {
      const timer = { fn, ms, cleared: false };
      timers.push(timer);
      return timer;
    },
    clearTimeout: (timer) => {
      timer.cleared = true;
    },
    location: { href: "https://app.test/" },
  };
  return { runtime, sockets, fetches, timers, pending: () => timers.filter((timer) => !timer.cleared) };
}

const open = (socket) => {
  socket.readyState = 1;
  socket.onopen?.({});
};
const receive = (socket, frame) =>
  socket.onmessage?.({ data: typeof frame === "string" ? frame : JSON.stringify(frame) });
const drop = (socket, code = 1006) => {
  socket.readyState = 3;
  socket.onclose?.({ code });
};
const problem = (status, data) =>
  new Response(JSON.stringify(data), { status, headers: { "Content-Type": "application/problem+json" } });

test("a bearer token travels as a subprotocol, with the scheme in any case", async () => {
  const { runtime, sockets } = fakeRuntime();
  start(request({ headers: async () => ({ authorization: `bearer ${TOKEN}` }) }), {}, {}, runtime);
  await settle();

  assert.equal(sockets[0].url, "wss://api.test/stream");
  assert.deepEqual(sockets[0].protocols, ["boto.v1", `boto.bearer.${ENCODED}`]);
});

test("a plain http url becomes ws", async () => {
  const { runtime, sockets } = fakeRuntime();
  start(request({ url: "http://api.test/stream" }), {}, {}, runtime);
  await settle();

  assert.equal(sockets[0].url, "ws://api.test/stream");
});

test("headers other than a Bearer token are refused by name, never by value", async () => {
  const { runtime, sockets } = fakeRuntime();
  const handle = start(
    request({ headers: async () => ({ Authorization: `Bearer ${TOKEN}`, "X-Tenant": "acme" }) }),
    {},
    {},
    runtime,
  );

  await assert.rejects(handle.done, (error) => {
    assert.equal(error.message, "a WebSocket cannot send these headers: X-Tenant");
    assert.doesNotMatch(error.message, /acme|\?\?>>/);
    return true;
  });
  assert.equal(sockets.length, 0);
});

test("a non-Bearer Authorization is refused by name", async () => {
  const { runtime } = fakeRuntime();
  const handle = start(request({ headers: async () => ({ Authorization: "Basic c2VjcmV0" }) }), {}, {}, runtime);

  await assert.rejects(handle.done, (error) => {
    assert.equal(error.message, "a WebSocket cannot send these headers: Authorization");
    assert.doesNotMatch(error.message, /c2VjcmV0/);
    return true;
  });
});

test("a rejected headers call rejects done", async () => {
  const { runtime, sockets } = fakeRuntime();
  const failure = new Error("no session");
  const handle = start(request({ headers: async () => Promise.reject(failure) }), {}, {}, runtime);

  await assert.rejects(handle.done, failure);
  assert.equal(sockets.length, 0);
});

test("the headers are read again on every connection", async () => {
  let reads = 0;
  const { runtime, sockets, timers } = fakeRuntime([], 0.5);
  const handle = start(
    request({
      headers: async () => {
        reads += 1;
        return BEARER;
      },
    }),
    {},
    {},
    runtime,
  );
  await settle();
  open(sockets[0]);
  drop(sockets[0], 1001);
  timers.at(-1).fn();
  await settle();

  assert.equal(reads, 2);
  assert.equal(sockets.length, 2);
  handle.stop();
});

test("a 1001 after open reconnects and runs onOpen again", async () => {
  let opened = 0;
  const { runtime, sockets, timers } = fakeRuntime([], 0.5);
  const handle = start(request(), {}, { onOpen: () => (opened += 1) }, runtime);
  await settle();
  open(sockets[0]);
  drop(sockets[0], 1001);
  timers.at(-1).fn();
  await settle();
  open(sockets[1]);

  assert.equal(sockets.length, 2);
  assert.equal(opened, 2);
  handle.stop();
});

test("frames reach the handler by name with their id, boto.error goes to onInvalid", async () => {
  const { runtime, sockets } = fakeRuntime();
  const seen = [];
  const invalid = [];
  start(
    request(),
    { message: (data, meta) => seen.push([data, meta]) },
    { onInvalid: (problem) => invalid.push(problem) },
    runtime,
  );
  await settle();
  open(sockets[0]);
  receive(sockets[0], { event: "message", data: { text: "oi" }, id: 42 });
  receive(sockets[0], { event: "boto.error", data: { event: "message", errors: [{ field: "text" }] } });
  receive(sockets[0], { event: "unknown", data: 1 });
  receive(sockets[0], { event: "toString", data: 1 });

  assert.deepEqual(seen, [[{ text: "oi" }, { id: 42 }]]);
  assert.deepEqual(invalid, [{ event: "message", errors: [{ field: "text" }] }]);
});

test("invalid JSON closes the socket and rejects done", async () => {
  const { runtime, sockets } = fakeRuntime();
  const handle = start(request(), {}, {}, runtime);
  await settle();
  open(sockets[0]);
  receive(sockets[0], "{nope");

  await assert.rejects(handle.done, SyntaxError);
  assert.deepEqual(sockets[0].closes, [1000]);
});

test("a throwing handler closes the socket and rejects done with its error", async () => {
  const { runtime, sockets } = fakeRuntime();
  const boom = new Error("boom");
  const handle = start(request(), { message: () => { throw boom; } }, {}, runtime);
  await settle();
  open(sockets[0]);
  receive(sockets[0], { event: "message", data: 1 });

  await assert.rejects(handle.done, boom);
  assert.deepEqual(sockets[0].closes, [1000]);
});

test("frames after stop reach no handler", async () => {
  const { runtime, sockets } = fakeRuntime();
  const seen = [];
  const handle = start(request(), { message: (data) => seen.push(data) }, {}, runtime);
  await settle();
  open(sockets[0]);
  handle.stop();
  receive(sockets[0], { event: "message", data: 1 });

  assert.deepEqual(seen, []);
});

test("send writes a frame only while the socket is open and never buffers one", async () => {
  const { runtime, sockets, fetches } = fakeRuntime();
  const handle = start(request(), {}, {}, runtime);
  await settle();
  assert.equal(handle.send("message", { text: "antes" }), false);

  open(sockets[0]);
  assert.equal(handle.send("message", { text: "oi" }), true);
  assert.deepEqual(sockets[0].sent, [JSON.stringify({ event: "message", data: { text: "oi" } })]);

  drop(sockets[0], 1001);
  assert.equal(handle.send("message", { text: "perdido" }), false);
  handle.stop();
  assert.equal(fetches.length, 0);
});

test("onOpen runs once the socket opens and records the 101", async () => {
  const { runtime, sockets } = fakeRuntime();
  let opened = 0;
  const handle = start(request(), {}, { onOpen: () => (opened += 1) }, runtime);
  await settle();
  open(sockets[0]);

  assert.equal(opened, 1);
  assert.deepEqual(recorded.at(-1), { ref: "pedidos", op: "ticks", status: 101 });
  handle.stop();
});

test("a normal close resolves done without reconnecting", async () => {
  const { runtime, sockets, pending } = fakeRuntime();
  const handle = start(request(), {}, {}, runtime);
  await settle();
  open(sockets[0]);
  drop(sockets[0], 1000);

  await handle.done;
  assert.equal(pending().length, 0);
  assert.equal(sockets.length, 1);
});

test("fatal closes reject done with the code", async () => {
  for (const code of [1002, 1003, 1007, 1008, 1009]) {
    const { runtime, sockets, pending } = fakeRuntime();
    const handle = start(request(), {}, {}, runtime);
    await settle();
    open(sockets[0]);
    drop(sockets[0], code);

    await assert.rejects(
      handle.done,
      (error) =>
        error instanceof SocketError && error.status === code && error.message === `socket closed with code ${code}`,
    );
    assert.equal(pending().length, 0);
  }
});

test("a drop after open reconnects with doubling jittered backoff up to the cap", async () => {
  const { runtime, sockets, timers } = fakeRuntime([], 0.5);
  const reconnects = [];
  const handle = start(request(), {}, { onReconnect: (attempt, delay) => reconnects.push([attempt, delay]) }, runtime);
  await settle();
  for (let round = 0; round < 5; round++) {
    open(sockets[round]);
    drop(sockets[round], 1001);
    timers.at(-1).fn();
    await settle();
  }

  assert.deepEqual(reconnects, [
    [0, 1500],
    [1, 3000],
    [2, 6000],
    [3, 12000],
    [4, 15000],
  ]);
  handle.stop();
});

test("a received message restarts the backoff", async () => {
  const { runtime, sockets, timers } = fakeRuntime([], 0.5);
  const reconnects = [];
  const handle = start(request(), {}, { onReconnect: (attempt, delay) => reconnects.push([attempt, delay]) }, runtime);
  await settle();
  open(sockets[0]);
  drop(sockets[0], 1001);
  timers.at(-1).fn();
  await settle();
  open(sockets[1]);
  receive(sockets[1], { event: "message", data: 1 });
  drop(sockets[1], 1001);

  assert.deepEqual(reconnects.at(-1), [0, 1500]);
  handle.stop();
});

test("a drop before open reads the status with a plain GET that carries the headers", async () => {
  const { runtime, sockets, fetches, pending } = fakeRuntime([problem(401, { title: "sem sessão" })]);
  const handle = start(request(), {}, {}, runtime);
  await settle();
  drop(sockets[0]);
  await settle();

  assert.equal(fetches[0].url, URL_HTTPS);
  assert.equal(fetches[0].init.method, "GET");
  assert.deepEqual(fetches[0].init.headers, BEARER);
  assert.ok(fetches[0].init.signal);
  assert.deepEqual(recorded.at(-1), { ref: "pedidos", op: "ticks", status: 401 });
  assert.equal(pending().length, 0);
  await assert.rejects(handle.done, (error) => error.status === 401);
});

test("refused statuses other than 426, 408, 429 and 5xx reject done with the problem", async () => {
  for (const status of [400, 401, 403, 404, 422]) {
    const body = { type: "x", title: "motivo", status };
    const { runtime, sockets, pending } = fakeRuntime([problem(status, body)]);
    const handle = start(request(), {}, {}, runtime);
    await settle();
    drop(sockets[0]);

    await assert.rejects(handle.done, (error) => {
      assert.ok(error instanceof SocketError);
      assert.equal(error.status, status);
      assert.deepEqual(error.problem, body);
      return true;
    });
    assert.equal(pending().length, 0);
  }
});

test("a refused status without a JSON body rejects with the fallback problem", async () => {
  const { runtime, sockets } = fakeRuntime([new Response("not json", { status: 422, statusText: "Unprocessable" })]);
  const handle = start(request(), {}, {}, runtime);
  await settle();
  drop(sockets[0]);

  await assert.rejects(handle.done, (error) => {
    assert.deepEqual(error.problem, { type: "about:blank", title: "Unprocessable", status: 422 });
    return true;
  });
});

test("426, 408, 429 and 5xx reconnect with the backoff", async () => {
  for (const status of [426, 408, 429, 500, 503]) {
    const { runtime, sockets, timers, pending } = fakeRuntime([new Response(null, { status })]);
    const handle = start(request(), {}, {}, runtime);
    await settle();
    drop(sockets[0]);
    await settle();

    assert.equal(pending().length, 1, `status ${status}`);
    assert.equal(timers.at(-1).ms, 1500, `status ${status}`);
    handle.stop();
  }
});

test("2xx and 3xx reconnect too", async () => {
  const { runtime, sockets, pending } = fakeRuntime([new Response(null, { status: 200 })]);
  const handle = start(request(), {}, {}, runtime);
  await settle();
  drop(sockets[0]);
  await settle();

  assert.equal(pending().length, 1);
  handle.stop();
});

test("429 and 503 wait the Retry-After seconds, and a bad value falls back to the backoff", async () => {
  const cases = [
    [429, "2", 2000],
    [503, "7", 7000],
    [503, "soon", 1500],
  ];
  for (const [status, retryAfter, expected] of cases) {
    const { runtime, sockets, timers } = fakeRuntime([new Response(null, { status, headers: { "Retry-After": retryAfter } })]);
    const handle = start(request(), {}, {}, runtime);
    await settle();
    drop(sockets[0]);
    await settle();

    assert.equal(timers.at(-1).ms, expected, `status ${status} Retry-After ${retryAfter}`);
    handle.stop();
  }
});

test("a failed GET records status 0 and reconnects", async () => {
  const { runtime, sockets, pending } = fakeRuntime([new Error("offline")]);
  const handle = start(request(), {}, {}, runtime);
  await settle();
  drop(sockets[0]);
  await settle();

  assert.deepEqual(recorded.at(-1), { ref: "pedidos", op: "ticks", status: 0 });
  assert.equal(pending().length, 1);
  handle.stop();
});

test("stop is idempotent, closes with 1000, resolves done and cancels a pending reconnect", async () => {
  const { runtime, sockets, pending } = fakeRuntime();
  const handle = start(request(), {}, {}, runtime);
  await settle();
  open(sockets[0]);
  drop(sockets[0], 1001);
  handle.stop();
  handle.stop();

  await handle.done;
  assert.equal(pending().length, 0);
  assert.equal(sockets.length, 1);
  assert.deepEqual(sockets[0].closes, [1000]);
});

test("stop on an open socket closes it with 1000", async () => {
  const { runtime, sockets } = fakeRuntime();
  const handle = start(request(), {}, {}, runtime);
  await settle();
  open(sockets[0]);
  handle.stop();

  await handle.done;
  assert.deepEqual(sockets[0].closes, [1000]);
});

test("stop while headers are pending creates no socket", async () => {
  let release;
  const { runtime, sockets } = fakeRuntime();
  const handle = start(request({ headers: () => new Promise((resolve) => (release = resolve)) }), {}, {}, runtime);
  handle.stop();
  release(BEARER);

  await handle.done;
  await settle();
  assert.equal(sockets.length, 0);
});

test("stop while the GET is pending ignores its answer", async () => {
  let answer;
  const { runtime, sockets, pending } = fakeRuntime();
  runtime.fetch = () => new Promise((resolve) => (answer = resolve));
  const handle = start(request(), {}, {}, runtime);
  await settle();
  drop(sockets[0]);
  handle.stop();
  answer(new Response(null, { status: 426 }));

  await handle.done;
  await settle();
  assert.equal(pending().length, 0);
});

test("an aborted signal stops the socket, and one aborted before the call opens nothing", async () => {
  const controller = new AbortController();
  const { runtime, sockets } = fakeRuntime();
  const handle = start(request(), {}, { signal: controller.signal }, runtime);
  await settle();
  open(sockets[0]);
  controller.abort();

  await handle.done;
  assert.deepEqual(sockets[0].closes, [1000]);

  const second = fakeRuntime();
  await start(request(), {}, { signal: AbortSignal.abort() }, second.runtime).done;
  assert.equal(second.sockets.length, 0);
});
