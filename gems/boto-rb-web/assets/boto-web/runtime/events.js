
import { matchesKey, parseOn } from "./on.js";
import { ownerOf } from "../dom/morph.js";

export const MODEL_EVENTS = ["input", "change"];
// Fired before the component's module loads, these are held and run once its listeners exist.
export const EARLY_EVENTS = ["click", "submit"];

export function declaredTypes(root) {
  return [...root.querySelectorAll("[data-on]")].flatMap((el) => parseOn(el.dataset.on).map((entry) => entry.type));
}

export function listen(context, type, invoke) {
  if (context.listened.has(type)) return;
  context.listened.add(type);
  context.root.addEventListener(type, (ev) => {
    if (MODEL_EVENTS.includes(type)) assignModel(context, ev);
    dispatch(context, ev, invoke);
  });
}

// The [(model)] fields of root the user changed before the mount: the value differs from the one the server wrote.
export function typedModels(root) {
  return [...root.querySelectorAll("[data-model]")]
    .filter((el) => ownerOf(el) === root)
    .map((el) => ({ el, value: typedValue(el) }))
    .filter(({ value }) => value !== undefined);
}

export function typedValue(el) {
  if (el.type === "checkbox") return el.checked === el.defaultChecked ? undefined : el.checked;
  if (el.type === "radio") return el.checked && !el.defaultChecked ? el.value : undefined;
  if (el.localName === "select") return el.selectedIndex === initialIndex(el.options) ? undefined : el.value;
  return el.value === el.defaultValue ? undefined : el.value;
}

// Listens on doc in the capture phase and holds the EARLY_EVENTS aimed at a component not mounted yet.
// Returns take(root): the events held for root, in order, once.
export function holdEarlyEvents(doc, isMounted) {
  const held = new Map();
  const hold = (ev) => {
    const target = earlyTarget(ev);
    if (!target?.root || isMounted(target.root)) return;
    if (target.prevent) ev.preventDefault();
    held.set(target.root, [...(held.get(target.root) ?? []), ev]);
  };
  for (const type of EARLY_EVENTS) doc.addEventListener(type, hold, true);
  return (root) => {
    const events = held.get(root) ?? [];
    held.delete(root);
    return events;
  };
}

// The component of the nearest element that declares ev's type, and whether that element asks for .prevent.
export function earlyTarget(ev) {
  for (let el = ev.target; el?.dataset; el = el.parentElement) {
    const entries = el.dataset.on ? parseOn(el.dataset.on).filter((entry) => entry.type === ev.type) : [];
    if (entries.length) return { root: ownerOf(el), prevent: entries.some((entry) => entry.modifiers.prevent) };
  }
  return null;
}

// The option the browser shows before anyone picks: the one marked selected in the HTML, or the first.
// The render writes the state as the select's value attribute, so the server's choice is never marked.
function initialIndex(options) {
  return Math.max(0, [...options].findIndex((option) => option.defaultSelected));
}

function assignModel({ root, scope }, ev) {
  const el = ev.target.closest("[data-model]");
  if (!el || ownerOf(el) !== root) return;
  scope.setModel(el.dataset.model, el.type === "checkbox" ? el.checked : el.value);
}

// Delegation: the element with data-on belongs to the component around it, so a child's inner
// elements are left to the child's own listener.
export function dispatch(context, ev, invoke) {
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

// A child's emit arrives as a CustomEvent whose detail is the data; a DOM event gives its fields (see View::Event).
export function eventData(ev) {
  if (ev instanceof CustomEvent) return ev.detail;
  const el = ev.target;
  return {
    type: ev.type, value: el.value, checked: el.checked, key: ev.key, ctrl: ev.ctrlKey, shift: ev.shiftKey,
    alt: ev.altKey, meta: ev.metaKey, x: ev.clientX, y: ev.clientY, button: ev.button,
    target: { id: el.id, name: el.name, tag: el.localName, data: { ...el.dataset } },
  };
}
