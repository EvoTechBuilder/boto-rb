import assert from "node:assert/strict";
import { test } from "node:test";
import { selectedIndexFor, syncProps } from "../../../assets/boto-web/dom/sync.js";

const options = (...values) => values.map((value) => ({ value }));

// A fake <select>: the morph only reads and writes its options and selectedIndex.
const select = (values, selectedIndex) => ({ localName: "select", options: options(...values), selectedIndex, value: "" });

test("selectedIndexFor gives the index of the option with the render's value", () => {
  assert.equal(selectedIndexFor(options("a", "b", "c"), "b"), 1);
});

test("selectedIndexFor gives -1 when no option has the value, as assigning select.value does", () => {
  assert.equal(selectedIndexFor(options("a", "b"), "z"), -1);
  assert.equal(selectedIndexFor([], "a"), -1);
});

test("syncProps moves the select to the option the render selects after the options changed", () => {
  const target = select(["a", "b"], 0);
  target.options = options("x", "c", "d");
  syncProps(target, { localName: "select", value: "c" });
  assert.equal(target.selectedIndex, 1);
});

test("syncProps deselects a select whose render value is no longer an option", () => {
  const target = select(["a", "b"], 0);
  syncProps(target, { localName: "select", value: "z" });
  assert.equal(target.selectedIndex, -1);
});

test("syncProps leaves selectedIndex alone when it already matches the render", () => {
  const target = select(["a", "b"], 1);
  let writes = 0;
  Object.defineProperty(target, "selectedIndex", {
    get: () => 1,
    set: () => {
      writes += 1;
    },
  });
  syncProps(target, { localName: "select", value: "b" });
  assert.equal(writes, 0);
});
