// Interface: send(envelope), subscribe(view, handler, components) and close(). The function subscribe returns may carry
// opened, a promise of the moment the server takes the messages; without it, the runtime takes the stream as open.
// Swapping the transport (WebSocket, later) changes nothing else in the runtime.

import { parseResponse } from "./protocol.js";
import { openEventStream } from "./sse_stream.js";

const CSRF_SELECTOR = 'meta[name="csrf-token"]';

const defaultReadCsrf = () => globalThis.document?.querySelector(CSRF_SELECTOR)?.content;

export class HttpTransport {
  #base;
  #fetch;
  #timers;
  #readCsrf;
  #streams = new Set();

  constructor({ base = "", fetch = globalThis.fetch, timers = globalThis, readCsrf = defaultReadCsrf } = {}) {
    this.#base = base;
    // Calling fetch as a method of the transport throws "Illegal invocation" in browsers.
    this.#fetch = (...args) => fetch(...args);
    this.#timers = timers;
    this.#readCsrf = readCsrf;
  }

  async send(envelope) {
    const response = await this.#fetch(`${this.#base}/_boto/web`, {
      method: "POST",
      headers: { "content-type": "application/json", accept: "application/json", ...this.#csrfHeader() },
      body: JSON.stringify(envelope),
    });
    return parseResponse(await response.json());
  }

  // components: the live children as [{ path, snapshot }]; the server reads their channels from the snapshots.
  subscribe(viewSnapshot, handler, components = []) {
    const query = components.length ? `&components=${encodeURIComponent(JSON.stringify(components))}` : "";
    let markOpen;
    const opened = new Promise((resolve) => (markOpen = resolve));
    const stream = openEventStream({
      url: `${this.#base}/_boto/web/events?view=${encodeURIComponent(viewSnapshot)}${query}`,
      fetch: this.#fetch,
      timers: this.#timers,
      onEvent: (name, data) => toChannelEvent(name, data, handler),
      onOpen: markOpen,
    });
    this.#streams.add(stream);
    // A stream stopped before it opened settles opened too, so whoever waits for it does not wait forever.
    const unsubscribe = () => {
      markOpen();
      stream.stop();
      this.#streams.delete(stream);
    };
    unsubscribe.opened = opened;
    return unsubscribe;
  }

  close() {
    for (const stream of this.#streams) stream.stop();
    this.#streams.clear();
  }

  #csrfHeader() {
    const token = this.#readCsrf();
    return token ? { "X-CSRF-Token": token } : {};
  }
}

function toChannelEvent(name, data, handler) {
  let payload;
  try {
    payload = JSON.parse(data);
  } catch {
    return;
  }
  const { channel, paths } = payload ?? {};
  // A frame without paths is a view's: the handler gets the channel alone, as before the children.
  handler(paths ? { channel, paths, name } : { channel, name });
}

// Fake, in memory: the handler plays the server.
export class MemoryTransport {
  #handler;
  #subscribers = new Map();

  constructor(handler) {
    this.#handler = handler;
  }

  async send(envelope) {
    return parseResponse(await this.#handler(envelope));
  }

  subscribe(viewSnapshot, handler) {
    const handlers = this.#subscribers.get(viewSnapshot) ?? new Set();
    handlers.add(handler);
    this.#subscribers.set(viewSnapshot, handlers);
    return () => {
      handlers.delete(handler);
    };
  }

  push(viewSnapshot, event) {
    for (const handler of this.#subscribers.get(viewSnapshot) ?? []) handler(event);
  }

  close() {
    this.#subscribers.clear();
  }
}
