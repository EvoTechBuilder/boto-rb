// Moves between the project's views without a reload: fetch the HTML, morph the body, follow the history.

import { morph } from "./morph.js";

const samePath = (a, b) => a.pathname === b.pathname && a.search === b.search;
const KEYS = ["metaKey", "ctrlKey", "shiftKey", "altKey", "defaultPrevented"];
const OPT_OUT = ["download", "data-reload"];

export function shouldIntercept(link, event, location) {
  const url = new URL(link.href, location.href);
  const target = link.getAttribute("target");
  return (
    event.button === 0 &&
    !KEYS.some((key) => event[key]) &&
    !(target && target !== "_self") &&
    !OPT_OUT.some((attr) => link.hasAttribute(attr)) &&
    !link.getAttribute("rel")?.split(" ").includes("external") &&
    url.origin === location.origin &&
    !(url.hash && samePath(url, location))
  );
}

// env: the browser globals, injected in tests.
export function createNavigation({ runtime, env = globalThis }) {
  let shown = env.location.href;

  // history: "push" or "replace" writes the address bar; nothing (a popstate) leaves it as it is.
  async function navigate(url, history) {
    const doc = await fetchPage(url, env);
    if (!doc) return env.location.assign(url);

    // The old view goes first: a morph would keep its frozen interior.
    const swap = async () => {
      env.document.querySelector("boto-view")?.remove();
      // The layout's components too: they come back with the new page's snapshots.
      for (const root of env.document.querySelectorAll("[data-layout][data-component]")) root.remove();
      morph(env.document.body, doc.body.innerHTML);
      await runtime.start(env.document);
    };
    await (env.document.startViewTransition?.(swap).updateCallbackDone ?? swap());

    env.document.title = doc.title;
    if (history) env.history[history === "push" ? "pushState" : "replaceState"](null, "", url);
    if (history === "push") env.scrollTo(0, 0);
    shown = url;
  }

  return {
    navigate,
    listen() {
      env.document.addEventListener("click", (event) => {
        const link = event.target.closest("a[href]");
        if (!link || !shouldIntercept(link, event, env.location)) return;
        event.preventDefault();
        navigate(link.href, "push");
      });
      // A fragment change needs no page.
      env.addEventListener("popstate", () => {
        if (!samePath(new URL(shown), env.location)) navigate(env.location.href);
      });
    },
  };
}

async function fetchPage(url, env) {
  try {
    const res = await env.fetch(url, { headers: { accept: "text/html" } });
    if (!res.headers.get("content-type")?.includes("text/html")) return null;
    const doc = new env.DOMParser().parseFromString(await res.text(), "text/html");
    return doc;
  } catch {
    return null;
  }
}
