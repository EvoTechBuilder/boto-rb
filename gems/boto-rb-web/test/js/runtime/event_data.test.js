import { test } from "node:test";
import assert from "node:assert/strict";
import { eventData } from "../../../assets/boto-web/runtime/events.js";

test("a DOM event gives its fields and the target's id, name, tag and data-* attributes", () => {
  const target = { id: "row-3", name: "qty", localName: "button", value: "3", checked: false, dataset: { id: "3" } };
  const ev = { type: "keydown", key: "Enter", ctrlKey: true, shiftKey: false, altKey: false, metaKey: false, target };

  assert.deepEqual(eventData(ev), {
    type: "keydown", value: "3", checked: false, key: "Enter", ctrl: true, shift: false, alt: false, meta: false,
    x: undefined, y: undefined, button: undefined,
    target: { id: "row-3", name: "qty", tag: "button", data: { id: "3" } },
  });
});

test("a child's emit gives its detail, as before", () => {
  const detail = { order_id: 7 };

  assert.equal(eventData(new CustomEvent("saved", { detail })), detail);
});
