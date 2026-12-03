// Runs against the compiled events.ts (./out) by type_script_events_runtime_test.rb.
import { test as nodeTest } from "node:test";
import assert from "node:assert/strict";
import { createEventParser, openEventStream, EventStreamError } from "./out/events.js";
import { recorded } from "./out/telemetry.js";

// A test that waits on a promise that never settles fails instead of hanging the run.
const test = (name, fn) => nodeTest(name, { timeout: 2000 }, fn);
const encoder = new TextEncoder();
const settle = () => new Promise((resolve) => setImmediate(resolve));
const END = "event: boto.end\ndata: {}\n\n";

function parse(chunks) {
  const events = [];
  const retries = [];
  const parser = createEventParser(
    (type, data, id) => events.push({ type, data, id }),
    (ms) => retries.push(ms),
  );
  for (const chunk of chunks) parser.push(chunk);
  return { events, retries };
}

// Chunks are strings (encoded to UTF-8) or Uint8Arrays (sent as they are).
function stream(chunks, { close = true } = {}) {
  return new ReadableStream({
    start(controller) {
      for (const chunk of chunks) controller.enqueue(typeof chunk === "string" ? encoder.encode(chunk) : chunk);
      if (close) controller.close();
    },
  });
}

function sse(chunks, options) {
  return new Response(stream(chunks, options), { status: 200, headers: { "Content-Type": "text/event-stream" } });
}

// Each fetch takes the next response; an Error is thrown as a network failure.
function fakeRuntime(responses, random = 0.5) {
  const queue = [...responses];
  const calls = [];
  const timers = [];
  const runtime = {
    fetch: async (url, init) => {
      calls.push({ url, init });
      const next = queue.shift();
      if (next === undefined) throw new Error("unexpected fetch");
      if (next instanceof Error) throw next;
      return next;
    },
    random: () => random,
    setTimeout: (fn, ms) => {
      const timer = { fn, ms };
      timers.push(timer);
      return timer;
    },
    clearTimeout: () => {},
  };
  return { runtime, calls, timers };
}

function request(overrides = {}) {
  return {
    url: "http://api.test/stream",
    headers: async () => ({ Authorization: "Bearer t" }),
    op: "ticks",
    ref: "pedidos",
    ...overrides,
  };
}

test("an event split at every cut point parses the same", () => {
  const text = "event: tick\r\nid: 7\r\ndata: a\r\ndata: b\r\n\r\n";
  const expected = [{ type: "tick", data: "a\nb", id: "7" }];

  for (let cut = 0; cut <= text.length; cut++) {
    assert.deepEqual(parse([text.slice(0, cut), text.slice(cut)]).events, expected, `cut at ${cut}`);
  }
});

test("two events in one chunk are dispatched in order", () => {
  assert.deepEqual(parse(["event: a\ndata: 1\n\ndata: 2\n\n"]).events, [
    { type: "a", data: "1", id: undefined },
    { type: "message", data: "2", id: undefined },
  ]);
});

test("a CRLF split between chunks is one line break", () => {
  assert.deepEqual(parse(["data: a\r", "\n\n"]).events, [{ type: "message", data: "a", id: undefined }]);
});

test("a lone CR ends a line", () => {
  assert.deepEqual(parse(["data: a\r\r"]).events, [{ type: "message", data: "a", id: undefined }]);
});

test("a leading BOM is ignored", () => {
  assert.deepEqual(parse(["﻿data: a\n\n"]).events, [{ type: "message", data: "a", id: undefined }]);
});

test("comment lines are ignored", () => {
  assert.deepEqual(parse([": ping\n\n", "data: a\n\n"]).events, [{ type: "message", data: "a", id: undefined }]);
});

test("an event without data is not dispatched and clears its type", () => {
  assert.deepEqual(parse(["event: x\n\ndata: a\n\n"]).events, [{ type: "message", data: "a", id: undefined }]);
});

test("an id with NUL is ignored", () => {
  assert.deepEqual(parse(["id: 1\0\ndata: a\n\n"]).events, [{ type: "message", data: "a", id: undefined }]);
});

test("retry only takes digits", () => {
  assert.deepEqual(parse(["retry: abc\n\nretry: 5000\n\n"]).retries, [5000]);
});

test("a field without colon has an empty value and one space after the colon is removed", () => {
  assert.deepEqual(parse(["data\n\ndata:  a\n\n"]).events, [
    { type: "message", data: "", id: undefined },
    { type: "message", data: " a", id: undefined },
  ]);
});

test("a 500 reconnects after a jittered delay under the default retry", async () => {
  const { runtime, calls, timers } = fakeRuntime([new Response("", { status: 500 })], 0.5);
  const sub = openEventStream(request(), {}, {}, runtime);
  await settle();

  assert.equal(calls.length, 1);
  assert.deepEqual(timers.map((timer) => timer.ms), [1500]);
  assert.deepEqual(recorded.at(-1), { ref: "pedidos", op: "ticks", status: 500 });
  sub.stop();
});

test("a network error reconnects", async () => {
  const { runtime, timers } = fakeRuntime([new TypeError("fetch failed")]);
  const sub = openEventStream(request(), {}, {}, runtime);
  await settle();

  assert.equal(timers.length, 1);
  sub.stop();
});

test("a 401 does not reconnect and rejects done with the problem", async () => {
  const problem = { type: "about:blank", title: "Unauthorized", status: 401 };
  const { runtime, calls, timers } = fakeRuntime([
    new Response(JSON.stringify(problem), { status: 401, headers: { "Content-Type": "application/problem+json" } }),
  ]);
  const sub = openEventStream(request(), {}, {}, runtime);

  await assert.rejects(
    sub.done,
    (error) => error instanceof EventStreamError && error.status === 401 && error.problem.title === "Unauthorized",
  );
  assert.equal(calls.length, 1);
  assert.equal(timers.length, 0);
});

test("a 429 waits the Retry-After seconds", async () => {
  const { runtime, timers } = fakeRuntime([new Response("", { status: 429, headers: { "Retry-After": "7" } })]);
  const sub = openEventStream(request(), {}, {}, runtime);
  await settle();

  assert.deepEqual(timers.map((timer) => timer.ms), [7000]);
  sub.stop();
});

test("boto.end resolves done and does not reconnect", async () => {
  const { runtime, calls, timers } = fakeRuntime([sse([END])]);
  const sub = openEventStream(request(), {}, {}, runtime);
  await sub.done;
  await settle();

  assert.equal(calls.length, 1);
  assert.equal(timers.length, 0);
});

test("a body that ends without boto.end reconnects with the last event id", async () => {
  const seen = [];
  const reconnects = [];
  const handlers = { tick: (data, meta) => seen.push({ data, id: meta.id }) };
  const { runtime, calls, timers } = fakeRuntime([sse(["id: 5\nevent: tick\ndata: 1\n\n"]), sse([END])]);
  const sub = openEventStream(
    request(),
    handlers,
    { onReconnect: (attempt, delayMs) => reconnects.push([attempt, delayMs]) },
    runtime,
  );
  await settle();

  assert.deepEqual(seen, [{ data: 1, id: "5" }]);
  assert.equal(sub.lastEventId, "5");
  assert.deepEqual(timers.map((timer) => timer.ms), [1500]);
  timers[0].fn();
  await sub.done;

  assert.equal(calls[1].init.headers["Last-Event-ID"], "5");
  assert.deepEqual(reconnects, [[0, 1500]]);
});

test("stop after a reconnect was scheduled makes no new fetch and runs no handler", async () => {
  const { runtime, calls, timers } = fakeRuntime([new Response("", { status: 500 })]);
  const sub = openEventStream(request(), { tick: () => assert.fail("handler ran after stop") }, {}, runtime);
  await settle();
  sub.stop();
  sub.stop();
  timers.at(-1).fn();
  await settle();

  assert.equal(calls.length, 1);
  await sub.done;
});

test("an event that arrives after stop is discarded", async () => {
  let controller;
  let ran = false;
  const body = new ReadableStream({ start: (c) => (controller = c) });
  const { runtime } = fakeRuntime([new Response(body, { status: 200 })]);
  const sub = openEventStream(request(), { tick: () => (ran = true) }, {}, runtime);
  await settle();
  sub.stop();
  try {
    controller.enqueue(encoder.encode("event: tick\ndata: 1\n\n"));
  } catch {
    // stop closed the body, so the late bytes have nowhere to go
  }
  await settle();

  assert.equal(ran, false);
});

test("headers are read again on every connection", async () => {
  let reads = 0;
  const { runtime, timers } = fakeRuntime([new Response("", { status: 500 }), sse([END])]);
  const headers = async () => {
    reads += 1;
    return {};
  };
  const sub = openEventStream({ ...request(), headers }, {}, {}, runtime);
  await settle();
  timers[0].fn();
  await sub.done;

  assert.equal(reads, 2);
});

test("the delay doubles per attempt and stops at the cap", async () => {
  const failures = Array.from({ length: 5 }, () => new Response("", { status: 500 }));
  const { runtime, timers } = fakeRuntime([...failures, sse([END])], 0.999);
  const sub = openEventStream(request(), {}, {}, runtime);
  for (let i = 0; i < 5; i++) {
    await settle();
    timers.at(-1).fn();
  }
  await sub.done;

  assert.deepEqual(
    timers.map((timer) => timer.ms),
    [2997, 5994, 11988, 23976, 29970],
  );
});

test("a multi-byte character split between chunks reaches the handler whole", async () => {
  const bytes = encoder.encode('event: tick\ndata: "é"\n\n' + END);
  const cut = bytes.indexOf(0xc3) + 1;
  const seen = [];
  const { runtime } = fakeRuntime([sse([bytes.slice(0, cut), bytes.slice(cut)])]);
  const sub = openEventStream(request(), { tick: (data) => seen.push(data) }, {}, runtime);
  await sub.done;

  assert.deepEqual(seen, ["é"]);
});

test("aborting the signal stops the subscription", async () => {
  const controller = new AbortController();
  const { runtime, timers } = fakeRuntime([new Response("", { status: 500 })]);
  const sub = openEventStream(request(), {}, { signal: controller.signal }, runtime);
  await settle();
  controller.abort();
  await sub.done;

  assert.equal(timers.length, 1);
});

test("a handler that throws rejects done and stops the stream", async () => {
  const { runtime, timers } = fakeRuntime([sse(["event: tick\ndata: {nope\n\n"])]);
  const sub = openEventStream(request(), { tick: () => {} }, {}, runtime);

  await assert.rejects(sub.done, SyntaxError);
  assert.equal(timers.length, 0);
});
