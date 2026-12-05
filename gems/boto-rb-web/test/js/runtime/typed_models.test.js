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

test("a select returns its value only when another option than the initial one was picked", () => {
  const option = (defaultSelected) => ({ defaultSelected });
  assert.equal(typedValue({ localName: "select", value: "b", selectedIndex: 1, options: [option(true), option(false)] }), "b");
  assert.equal(typedValue({ localName: "select", value: "a", selectedIndex: 0, options: [option(true), option(false)] }), undefined);
});

test("a select with no option marked selected starts on the first: that is not a pick", () => {
  const options = [{ defaultSelected: false }, { defaultSelected: false }];
  assert.equal(typedValue({ localName: "select", value: "1", selectedIndex: 0, options }), undefined);
  assert.equal(typedValue({ localName: "select", value: "2", selectedIndex: 1, options }), "2");
});
