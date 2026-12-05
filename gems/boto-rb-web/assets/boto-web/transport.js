// Interface of PROTOCOL.md: send(envelope), subscribe(view, handler), close().
// Swapping the transport (WebSocket, later) changes nothing else in the runtime.

import { parseResponse } from "./protocol.js";

export class HttpTransport {
  #base;
  #fetch;
  #EventSource;
  #sources = new Set();

  constructor({ base = "", fetch = globalThis.fetch, EventSource = globalThis.EventSource } = {}) {
    this.#base = base;
    // Calling fetch as a method of the transport throws "Illegal invocation" in browsers.
    this.#fetch = (...args) => fetch(...args);
    this.#EventSource = EventSource;
  }

  async send(envelope) {
    const response = await this.#fetch(`${this.#base}/_boto/web`, {
      method: "POST",
      headers: { "content-type": "application/json", accept: "application/json" },
      body: JSON.stringify(envelope),
    });
    return parseResponse(await response.json());
  }

  // Messages are unnamed: the server puts the event name in data, since EventSource has no wildcard.
  subscribe(viewSnapshot, handler) {
    const url = `${this.#base}/_boto/web/events?view=${encodeURIComponent(viewSnapshot)}`;
    const source = new this.#EventSource(url);
    source.addEventListener("message", (event) => handler(JSON.parse(event.data)));
    this.#sources.add(source);
    return () => {
      source.close();
      this.#sources.delete(source);
    };
  }

  close() {
    for (const source of this.#sources) source.close();
    this.#sources.clear();
  }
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
