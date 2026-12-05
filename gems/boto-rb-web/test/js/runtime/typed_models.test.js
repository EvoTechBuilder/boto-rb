import { test } from "node:test";
import assert from "node:assert/strict";
import { typedValue } from "../../../assets/boto-web/runtime/events.js";

test("a text field typed into returns its value; one left as rendered returns nothing", () => {
  assert.equal(typedValue({ type: "text", value: "Ana", defaultValue: "" }), "Ana");
  assert.equal(typedValue({ type: "text", value: "", defaultValue: "" }), undefined);
});

test("a checkbox returns its checked state only when the user toggled it", () => {
  assert.equal(typedValue({ type: "checkbox", checked: true, defaultChecked: false }), true);
  assert.equal(typedValue({ type: "checkbox", checked: false, defaultChecked: true }), false);
  assert.equal(typedValue({ type: "checkbox", checked: true, defaultChecked: true }), undefined);
});

test("a radio returns its value only when the user checked it", () => {
  assert.equal(typedValue({ type: "radio", value: "b", checked: true, defaultChecked: false }), "b");
  assert.equal(typedValue({ type: "radio", value: "a", checked: false, defaultChecked: true }), undefined);
});

test("a select returns its value only when another option was picked", () => {
  const option = (selected, defaultSelected) => ({ selected, defaultSelected });
  assert.equal(typedValue({ localName: "select", value: "b", options: [option(false, true), option(true, false)] }), "b");
  assert.equal(typedValue({ localName: "select", value: "a", options: [option(true, true), option(false, false)] }), undefined);
});
