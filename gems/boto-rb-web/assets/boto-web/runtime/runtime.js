// Mounts the views and components of the page and keeps the view's snapshot; sends envelopes through the transport.

import { mountComponent, pathOf } from "./component.js";
import { createHooks } from "./hooks.js";
import { createLive } from "./live.js";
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
  runCommands = () => {},
}) {
  let viewToken = null;
  const mounted = new WeakSet();
  const roots = new Set();
  const components = new WeakMap();
  // The roots whose module subscribes, and the page's one live stream (opened again when its request changes).
  const live = new Set();
  const liveStream = createLive(transport, refreshAt);
  let liveKey;
  let takeEarly = null;

  // An expired snapshot: the page is fetched again and each mounted component takes its new snapshot.
  async function renew() {
    const fresh = await fetchSnapshots();
    viewToken = fresh.view;
    for (const root of roots) {
      const snapshot = fresh.components[JSON.stringify(pathOf(root))];
      if (snapshot) root.dataset.snapshot = snapshot;
    }
    syncLive();
  }

  // The page's stream: the view's snapshot and the snapshots of its live children, so the server reads their channels
  // from the current inputs. It is opened again when any of them changes (see createLive: nothing is lost meanwhile).
  function syncLive() {
    const request = liveRequest();
    const key = JSON.stringify(request);
    if (key === liveKey) return;
    liveKey = key;
    liveStream.open(request);
  }

  function liveRequest() {
    if (!live.size) return null;
    const children = [...live].filter((root) => pathOf(root).length);
    const components = children.map((root) => ({ path: pathOf(root), snapshot: root.dataset.snapshot }));
    return { view: viewToken, components };
  }

  // A message's path names the root to refresh ([] is the view); a root that is gone refreshes nothing.
  function refreshAt(path) {
    const key = JSON.stringify(path);
    for (const root of roots) {
      if (JSON.stringify(pathOf(root)) === key) components.get(root)?.refresh();
    }
  }

  const runtime = {
    hooks,
    runCommands,
    viewToken: () => viewToken,
    componentOf: (el) => components.get(el),
    takeEarlyEvents: (root) => takeEarly?.(root) ?? [],
    setViewToken(token) {
      viewToken = token;
    },
    syncLive,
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
    // Drops the removed roots and their live flag; the page stream follows at the next syncLive.
    sweep() {
      for (const root of roots) {
        if (root.isConnected) continue;
        roots.delete(root);
        live.delete(root);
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
      // The layout's components are outside the view: mount runs once per root, so a repeat is a no-op.
      for (const root of doc.querySelectorAll("[data-layout][data-component]")) await runtime.mount(root);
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
        if (module.live) live.add(node);
      }
      syncLive();
    },
  };
  return runtime;
}
