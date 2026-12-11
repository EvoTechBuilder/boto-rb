// Binds each data-hook element to the project's module at boto-web/hooks/<name>.js and calls its mounted, updated and removed.

import { ownerOf } from "../dom/morph.js";

// A kit's hook is written "kit/name": the one slash is the only place a name may have two segments.
const NAME = /^[a-z0-9_-]+(\/[a-z0-9_-]+)?$/;
export const hookUrl = (name, moduleUrl = import.meta.url) => new URL(`../hooks/${name}.js`, moduleUrl).href;
const defaultLoad = (name) => import(hookUrl(name));

// The name is in the path of the import, so anything else is refused before it gets there.
export function hookName(el) {
  const name = el.dataset.hook;
  if (name === undefined) return null;
  if (NAME.test(name)) return name;
  console.warn(`boto-web: hook "${name}" ignored, the name must match [a-z0-9_-]+ or kit/[a-z0-9_-]+`);
  return null;
}

// The connected hook elements whose nearest component is owner (null for the page).
export function hooksOwnedBy(root, owner) {
  return [...root.querySelectorAll("[data-hook]")].filter(
    (el) => el.isConnected && ownerOf(el) === owner && hookName(el) !== null,
  );
}

export function diffHooks(before, after) {
  const was = new Set(before);
  const now = new Set(after);
  return {
    mounted: after.filter((el) => !was.has(el)),
    updated: after.filter((el) => was.has(el)),
    removed: before.filter((el) => !now.has(el)),
  };
}

export function createHooks({ load = defaultLoad } = {}) {
  const modules = new Map(); // name -> the module's promise, so each module loads once
  const live = new Map(); // element -> name, for the hooks mounted and not removed yet

  const moduleFor = (name) => {
    if (!modules.has(name)) {
      const pending = load(name);
      modules.set(name, pending);
      pending.catch(() => modules.delete(name)); // a failed load is tried again on the next sync
    }
    return modules.get(name);
  };

  // Bookkeeping runs before the first await, so each sync sees the state of its own call.
  // updated runs only after a morph of the owner; a mount or a block swap passes update: false.
  async function sync(root, { owner, update }) {
    const before = [...live.keys()].filter((el) => !el.isConnected || ownerOf(el) === owner);
    const { mounted, updated, removed } = diffHooks(before, hooksOwnedBy(root, owner));
    const calls = [];
    for (const el of removed) {
      calls.push([live.get(el), "removed", el]);
      live.delete(el);
    }
    for (const el of mounted) calls.push(bind(el));
    for (const el of updated) {
      const name = hookName(el);
      if (name !== live.get(el)) {
        calls.push([live.get(el), "removed", el], bind(el));
      } else if (update) {
        calls.push([name, "updated", el]);
      }
    }
    for (const [name, method, el] of calls) await call(name, method, el);
  }

  function bind(el) {
    const name = hookName(el);
    live.set(el, name);
    return [name, "mounted", el];
  }

  async function call(name, method, el) {
    const module = await moduleFor(name);
    await module[method]?.(el);
  }

  return { sync };
}
