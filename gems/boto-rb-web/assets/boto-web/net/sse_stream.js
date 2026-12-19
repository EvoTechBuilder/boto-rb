// Keeps one SSE stream open, reconnecting with Last-Event-ID; stop() ends it.

import { createEventParser } from "./sse.js";

export const BASE_DELAY_MS = 1000;
export const MAX_DELAY_MS = 30000;
const RETRY_STATUSES = [408, 429, 503];

const isClientError = (status) => status >= 400 && status < 500;
const retryAfterMs = (response) => {
  const value = response.headers.get("Retry-After");
  return value !== null && Number.isFinite(Number(value)) ? Number(value) * 1000 : undefined;
};

// onOpen runs on each connection the server accepted: from then on, a message published reaches it.
export function openEventStream({ url, fetch, timers = globalThis, onEvent, onOpen = () => {}, onRefused = () => {} }) {
  const controller = new AbortController();
  let lastEventId;
  let retryMs = BASE_DELAY_MS;
  let failures = 0;
  let stopped = false;
  let timer;

  // abort() also errors the body being read, so consume() ends.
  function stop() {
    if (stopped) return;
    stopped = true;
    timers.clearTimeout(timer);
    controller.abort();
  }

  function reconnect(override) {
    if (stopped) return;
    const delay = override ?? Math.min(MAX_DELAY_MS, retryMs * 2 ** failures);
    failures += 1;
    timer = timers.setTimeout(connect, delay);
  }

  // A 4xx stops the stream, except the ones that may pass later; those wait Retry-After when it comes.
  function refused(response) {
    const { status } = response;
    onRefused(response);
    if (isClientError(status) && !RETRY_STATUSES.includes(status)) return stop();
    reconnect(RETRY_STATUSES.includes(status) ? retryAfterMs(response) : undefined);
  }

  function dispatch(type, data, id) {
    if (stopped) return;
    failures = 0;
    if (id !== undefined) lastEventId = id;
    onEvent(type, data);
  }

  async function consume(response) {
    const reader = response.body.getReader();
    const decoder = new TextDecoder();
    const parser = createEventParser(dispatch, (ms) => (retryMs = ms));
    for (;;) {
      const { done, value } = await reader.read();
      if (done) return;
      parser.push(decoder.decode(value, { stream: true }));
    }
  }

  async function connect() {
    if (stopped) return;
    let response;
    try {
      response = await fetch(url, {
        method: "GET",
        headers: { Accept: "text/event-stream", ...(lastEventId === undefined ? {} : { "Last-Event-ID": lastEventId }) },
        signal: controller.signal,
      });
    } catch {
      return reconnect();
    }
    if (!response.ok) return refused(response);
    if (!response.body) return reconnect();
    onOpen();
    // A broken body is a dropped connection: it reconnects below.
    await consume(response).catch(() => {});
    reconnect();
  }

  void connect();
  return { stop };
}
