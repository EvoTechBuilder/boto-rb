import { test } from "node:test";
import assert from "node:assert/strict";
import { earlyTarget, holdEarlyEvents } from "../../../assets/boto-web/runtime/events.js";

const ROOT = { name: "cart" };
const element = (on, parentElement = null) => ({
  dataset: on ? { on } : {},
  parentElement,
  hasAttribute: () => false,
  closest: () => ROOT,
});

function fakeDocument() {
  const listeners = [];
  return {
    listeners,
    addEventListener: (type, fn, capture) => listeners.push({ type, fn, capture }),
    fire: (ev) => listeners.filter((l) => l.type === ev.type).forEach((l) => l.fn(ev)),
  };
}

const event = (type, target) => ({ type, target, prevented: false, preventDefault() { this.prevented = true; } });

test("the nearest element that declares the event's type gives the component and the .prevent", () => {
  const button = element("click.prevent:add", element("submit:save"));
  const span = { dataset: {}, parentElement: button };

  assert.deepEqual(earlyTarget(event("click", span)), { root: ROOT, prevent: true });
  assert.deepEqual(earlyTarget(event("submit", span)), { root: ROOT, prevent: false });
  assert.equal(earlyTarget(event("click", element(null))), null);
});

test("a click before the mount is held in capture and taken once, in order", () => {
  const doc = fakeDocument();
  const take = holdEarlyEvents(doc, () => false);
  const first = event("click", element("click:add"));
  const second = event("click", element("click.prevent:remove"));

  doc.fire(first);
  doc.fire(second);

  assert.ok(doc.listeners.every((l) => l.capture));
  assert.deepEqual(take(ROOT), [first, second]);
  assert.deepEqual(take(ROOT), []);
  assert.equal(first.prevented, false);
  assert.equal(second.prevented, true);
});

test("a click on a mounted component is left to its own listener", () => {
  const doc = fakeDocument();
  const take = holdEarlyEvents(doc, () => true);
  const click = event("click", element("click.prevent:add"));

  doc.fire(click);

  assert.deepEqual(take(ROOT), []);
  assert.equal(click.prevented, false);
});
