
import { matchesKey, parseOn } from "./on.js";
import { ownerOf } from "../dom/morph.js";

export const MODEL_EVENTS = ["input", "change"];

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
  if (el.localName === "select") return [...el.options].some((o) => o.selected !== o.defaultSelected) ? el.value : undefined;
  return el.value === el.defaultValue ? undefined : el.value;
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
