// Interface: send(envelope), subscribe(view, handler, components) and close(). The function subscribe returns may carry
// opened, a promise of the moment the server takes the messages; without it, the runtime takes the stream as open.
// Swapping the transport (WebSocket, later) changes nothing else in the runtime.

import { ProtocolError, parseResponse } from "./protocol.js";
import { openEventStream } from "./sse_stream.js";

const CSRF_SELECTOR = 'meta[name="csrf-token"]';

// A page younger than this got its token at load: losing it right away means cookies are blocked, not an expired session.
const SESSION_RELOAD_AFTER_MS = 10_000;

const defaultReadCsrf = () => globalThis.document?.querySelector(CSRF_SELECTOR)?.content;
// The 401 of an expired login names the login page: the browser goes there with return_to, this page's path and query
// without the app's mount prefix (the server adds it back). Only a path of this site is followed.
function leaveForLogin(response, base, location = globalThis.location) {
  const header = response.status === 401 ? response.headers.get("X-Boto-Login") : null;
  const target = header?.startsWith("/") && new URL(header, location.href);
  if (target?.origin !== location.origin) return false;
  target.searchParams.set("return_to", location.pathname.replace(base, "") + location.search);
  location.assign(target);
  return true;
}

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
    // The page is leaving for the login: the answer is not parsed, the caller gets a ProtocolError as for any refusal.
    if (leaveForLogin(response, this.#base)) throw new ProtocolError({ status: 401, reason: "login" });
    // A session with no CSRF token (expired, or cleared in another tab): the reload goes through the login or brings a
    // new token. The refusal itself fails as any other: the page is already leaving.
    if (response.headers.get("X-Boto-Csrf") === "session" && performance.now() > SESSION_RELOAD_AFTER_MS) {
      location.reload();
    }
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
      onRefused: (response) => leaveForLogin(response, this.#base),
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
