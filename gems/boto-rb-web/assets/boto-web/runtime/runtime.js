// Mounts the views and components of the page and keeps the view's snapshot; sends envelopes through the transport.

import { mountComponent, pathOf } from "./component.js";
import { createHooks } from "./hooks.js";
import { liveRefresh } from "./live.js";
import { holdEarlyEvents } from "./events.js";
import { ProtocolError } from "../net/protocol.js";

// The components sit next to the runtime, so the URL is resolved from its module (wherever the app is mounted).
export const componentUrl = (name, moduleUrl = import.meta.url) =>
  new URL(`../components/${name.replaceAll("::", "--")}.js`, moduleUrl).href;
const isExpired = (error) => error instanceof ProtocolError && error.reason === "expired";

// The snapshots of a freshly rendered page: the view's (under the key of an empty path) and each component's.
export async function fetchPageSnapshots(url = globalThis.location.href) {
  const html = await (await globalThis.fetch(url)).text();
  const doc = new globalThis.DOMParser().parseFromString(html, "text/html");
  const components = {};
  for (const el of doc.querySelectorAll("[data-component]")) {
    components[JSON.stringify(pathOf(el))] = el.dataset.snapshot;
  }
  return { view: components["[]"], components };
}

export function createRuntime({
  transport,
  importModule = (url) => import(url),
  fetchSnapshots = fetchPageSnapshots,
  hooks = createHooks(),
}) {
  let viewToken = null;
  const mounted = new WeakSet();
  const roots = new Set();
  const components = new WeakMap();
  const stops = new Map();
  let takeEarly = null;

  // An expired snapshot: the page is fetched again and each mounted component takes its new snapshot.
  async function renew() {
    const fresh = await fetchSnapshots();
    viewToken = fresh.view;
    for (const root of roots) {
      const snapshot = fresh.components[JSON.stringify(pathOf(root))];
      if (snapshot) root.dataset.snapshot = snapshot;
    }
  }

  const runtime = {
    hooks,
    viewToken: () => viewToken,
    componentOf: (el) => components.get(el),
    takeEarlyEvents: (root) => takeEarly?.(root) ?? [],
    setViewToken(token) {
      viewToken = token;
    },
    // build() runs on each try, so the retry reads the renewed snapshots; a second expiry propagates.
    async send(build) {
      try {
        return await transport.send(build());
      } catch (error) {
        if (!isExpired(error)) throw error;
        await renew();
        return transport.send(build());
      }
    },
    // Drops the removed roots and stops their live refresh.
    sweep() {
      for (const root of roots) {
        if (root.isConnected) continue;
        roots.delete(root);
        stops.get(root)?.();
        stops.delete(root);
      }
    },
    async start(doc) {
      // Once per page: a navigation starts again on the same document.
      takeEarly ??= holdEarlyEvents(doc, (root) => components.has(root));
      runtime.sweep();
      const view = doc.querySelector("boto-view[data-component]");
      if (view) {
        viewToken = view.dataset.snapshot;
        await runtime.mount(view);
      }
      // The page's own hooks; the components' hooks are synced by each component's morph.
      await hooks.sync(doc, { owner: null, update: false });
    },
    // Mounts the components under el (el included) that are not mounted yet, outside in.
    async mount(el) {
      const nodes = [...el.querySelectorAll("[data-component]")];
      if (el.hasAttribute("data-component")) nodes.unshift(el);
      for (const node of nodes) {
        if (mounted.has(node)) continue;
        mounted.add(node);
        const module = await importModule(componentUrl(node.dataset.component));
        const component = mountComponent(node, { module, runtime });
        roots.add(node);
        components.set(node, component);
        if (module.live && node.localName === "boto-view") {
          stops.set(node, liveRefresh(transport, runtime.viewToken(), component.refresh));
        }
      }
    },
  };
  return runtime;
}
