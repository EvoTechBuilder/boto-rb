import { test } from "node:test";
import assert from "node:assert/strict";
import { openEventStream, BASE_DELAY_MS, MAX_DELAY_MS } from "../../../assets/boto-web/net/sse_stream.js";

const encoder = new TextEncoder();
const settle = () => new Promise((resolve) => setImmediate(resolve));

// A body of the given text; with close: false it stays open, as a live stream does.
function sse(text, { close = true } = {}) {
  const body = new ReadableStream({
    start(controller) {
      if (text) controller.enqueue(encoder.encode(text));
      if (close) controller.close();
    },
  });
  return new Response(body, { status: 200, headers: { "Content-Type": "text/event-stream" } });
}

// Each fetch takes the next answer; an Error is thrown as a network failure.
function fakeFetch(answers) {
  const queue = [...answers];
  const calls = [];
  const fetch = async (url, init) => {
    calls.push({ url, init });
    const next = queue.shift();
    if (next === undefined) throw new Error("unexpected fetch");
    if (next instanceof Error) throw next;
    return next;
  };
  return { fetch, calls };
}

// Timers are recorded, not run: the test fires them by hand.
function fakeClock() {
  const timers = [];
  return {
    timers,
    setTimeout: (fn, ms) => {
      const timer = { fn, ms, cleared: false };
      timers.push(timer);
      return timer;
    },
    clearTimeout: (timer) => {
      if (timer) timer.cleared = true;
    },
  };
}

function open({ answers, onEvent = () => {} }) {
  const { fetch, calls } = fakeFetch(answers);
  const clock = fakeClock();
  const stream = openEventStream({ url: "http://api.test/_boto/web/events?view=v1", fetch, timers: clock, onEvent });
  return { stream, calls, timers: clock.timers };
}

test("a body that ends reconnects after the base wait and sends the last event id", async () => {
  const seen = [];
  const { stream, calls, timers } = open({
    answers: [sse('id: 5\nevent: tick\ndata: {"channel":"a"}\n\n'), sse("", { close: false })],
    onEvent: (type, data) => seen.push({ type, data }),
  });
  await settle();

  assert.deepEqual(seen, [{ type: "tick", data: '{"channel":"a"}' }]);
  assert.deepEqual(timers.map((timer) => timer.ms), [BASE_DELAY_MS]);

  timers[0].fn();
  await settle();

  assert.equal(calls.length, 2);
  assert.equal(calls[1].init.headers["Last-Event-ID"], "5");
  assert.equal(calls[0].init.headers["Last-Event-ID"], undefined);
  stream.stop();
});

test("failures wait longer each time, doubling up to the cap", async () => {
  const answers = Array.from({ length: 7 }, () => new Error("network down"));
  const { stream, timers } = open({ answers });
  await settle();

  for (let i = 0; i < 6; i++) {
    timers.at(-1).fn();
    await settle();
  }

  assert.deepEqual(
    timers.map((timer) => timer.ms),
    [1000, 2000, 4000, 8000, 16000, MAX_DELAY_MS, MAX_DELAY_MS],
  );
  stream.stop();
});

test("a refused status reconnects too", async () => {
  const { stream, timers } = open({ answers: [new Response("", { status: 503 })] });
  await settle();

  assert.deepEqual(timers.map((timer) => timer.ms), [BASE_DELAY_MS]);
  stream.stop();
});

test("a 404 stops the stream: no reconnect and no new fetch", async () => {
  const { stream, calls, timers } = open({ answers: [new Response("", { status: 404 })] });
  await settle();

  assert.equal(timers.length, 0);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].init.signal.aborted, true);
  stream.stop();
});

test("a 429 with Retry-After waits the given seconds", async () => {
  const { stream, timers } = open({
    answers: [new Response("", { status: 429, headers: { "Retry-After": "7" } })],
  });
  await settle();

  assert.deepEqual(timers.map((timer) => timer.ms), [7000]);
  stream.stop();
});

test("a 503 without Retry-After waits the growing base wait", async () => {
  const { stream, timers } = open({ answers: [new Response("", { status: 503 })] });
  await settle();

  assert.deepEqual(timers.map((timer) => timer.ms), [BASE_DELAY_MS]);
  stream.stop();
});

test("retry from the server sets the base wait", async () => {
  const { stream, timers } = open({ answers: [sse("retry: 5000\n\n")] });
  await settle();

  assert.deepEqual(timers.map((timer) => timer.ms), [5000]);
  stream.stop();
});

test("a connection that delivered events starts the wait again", async () => {
  const { stream, timers } = open({
    answers: [new Error("down"), sse('event: tick\ndata: {"channel":"a"}\n\n'), sse("", { close: false })],
  });
  await settle();
  timers[0].fn();
  await settle();

  assert.deepEqual(timers.map((timer) => timer.ms), [BASE_DELAY_MS, BASE_DELAY_MS]);
  stream.stop();
});

test("stop clears the pending reconnect, makes no new fetch and aborts the open request", async () => {
  const { stream, calls, timers } = open({ answers: [new Response("", { status: 500 })] });
  await settle();
  const signal = calls[0].init.signal;

  stream.stop();
  stream.stop();
  await settle();

  assert.equal(timers[0].cleared, true);
  assert.equal(signal.aborted, true);
  assert.equal(calls.length, 1);
});


test("onOpen runs when the server accepts the stream, not on a refused one", async () => {
  const opened = [];
  const { fetch } = fakeFetch([new Response("", { status: 503 }), sse("", { close: false })]);
  const clock = fakeClock();
  const stream = openEventStream({ url: "http://api.test/e", fetch, timers: clock, onEvent: () => {}, onOpen: () => opened.push(true) });
  await settle();
  assert.deepEqual(opened, []);

  clock.timers[0].fn();
  await settle();
  assert.deepEqual(opened, [true]);
  stream.stop();
});
