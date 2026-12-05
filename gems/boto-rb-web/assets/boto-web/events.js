// DOM events of a component: the [(model)] inputs and the data-on entries that run a handler.

import { matchesKey, parseOn } from "./on.js";
import { ownerOf } from "./morph.js";

export const MODEL_EVENTS = ["input", "change"];

// The event types the render's data-on entries declare.
export function declaredTypes(root) {
  return [...root.querySelectorAll("[data-on]")].flatMap((el) => parseOn(el.dataset.on).map((entry) => entry.type));
}

// One listener per type on the component's root; invoke(context, el, handlerId, ev) runs the handler.
export function listen(context, type, invoke) {
  if (context.listened.has(type)) return;
  context.listened.add(type);
  context.root.addEventListener(type, (ev) => {
    if (MODEL_EVENTS.includes(type)) assignModel(context, ev);
    dispatch(context, ev, invoke);
  });
}

function assignModel({ root, scope }, ev) {
  const el = ev.target.closest("[data-model]");
  if (!el || ownerOf(el) !== root) return;
  scope.setModel(el.dataset.model, el.type === "checkbox" ? el.checked : el.value);
}

// Delegation: the element with data-on belongs to the component around it, so a child's inner
// elements are left to the child's own listener.
function dispatch(context, ev, invoke) {
  for (let el = ev.target; el && el !== context.root; el = el.parentElement) {
    if (!el.dataset.on || ownerOf(el) !== context.root) continue;
    for (const entry of parseOn(el.dataset.on)) {
      if (entry.type === ev.type && matchesKey(entry.modifiers, ev.key)) run(context, el, entry, ev, invoke);
    }
  }
}

function run(context, el, entry, ev, invoke) {
  const { prevent, stop, debounce } = entry.modifiers;
  if (prevent) ev.preventDefault();
  if (stop) ev.stopPropagation();
  debounced(context, el, debounce, () => invoke(context, el, entry.handler, ev));
}

function debounced({ timers }, el, ms, fn) {
  if (ms === undefined) return fn();
  clearTimeout(timers.get(el));
  timers.set(el, setTimeout(fn, ms));
}

// A child's emit arrives as a CustomEvent whose detail is the data; a DOM event gives its target's fields.
export function eventData(ev) {
  if (ev instanceof CustomEvent) return ev.detail;
  return { value: ev.target.value, checked: ev.target.checked, key: ev.key };
}
