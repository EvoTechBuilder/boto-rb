import { test } from "node:test";
import assert from "node:assert/strict";
import { alignNames, diffKeys } from "../../../assets/boto-web/dom/keyed.js";

// The final order as keys, from the plan (the new list read back through the entries).
const orderOf = (newKeys, plan) => plan.order.map((entry) => newKeys[entry.newIndex]);

test("an insert in the middle keeps every old key and adds the new one", () => {
  const plan = diffKeys(["a", "b", "c"], ["a", "x", "b", "c"]);
  assert.deepEqual(plan.removed, []);
  assert.deepEqual(plan.added, [1]);
  assert.deepEqual(plan.order, [
    { newIndex: 0, oldIndex: 0 },
    { newIndex: 1, oldIndex: null },
    { newIndex: 2, oldIndex: 1 },
    { newIndex: 3, oldIndex: 2 },
  ]);
});

test("a removal is listed by its old index and the rest keep their place", () => {
  const plan = diffKeys(["a", "b", "c"], ["a", "c"]);
  assert.deepEqual(plan.removed, [1]);
  assert.deepEqual(plan.added, []);
  assert.deepEqual(plan.order.map((entry) => entry.oldIndex), [0, 2]);
});

test("a reorder keeps all the nodes and gives the final order", () => {
  const newKeys = ["c", "a", "b"];
  const plan = diffKeys(["a", "b", "c"], newKeys);
  assert.deepEqual(plan.removed, []);
  assert.deepEqual(plan.added, []);
  assert.deepEqual(orderOf(newKeys, plan), ["c", "a", "b"]);
  assert.deepEqual(plan.order.map((entry) => entry.oldIndex), [2, 0, 1]);
});

test("replacing every key removes all the old ones and adds all the new", () => {
  const plan = diffKeys(["a", "b"], ["x", "y"]);
  assert.deepEqual(plan.removed, [0, 1]);
  assert.deepEqual(plan.added, [0, 1]);
  assert.deepEqual(plan.order.map((entry) => entry.oldIndex), [null, null]);
});

test("a key repeated in the new list is added again, the first one keeps the node", () => {
  const plan = diffKeys(["a"], ["a", "a"]);
  assert.deepEqual(plan.order, [
    { newIndex: 0, oldIndex: 0 },
    { newIndex: 1, oldIndex: null },
  ]);
  assert.deepEqual(plan.added, [1]);
  assert.deepEqual(plan.removed, []);
});

test("a key repeated in the old list keeps only the first node", () => {
  const plan = diffKeys(["a", "a"], ["a"]);
  assert.deepEqual(plan.order, [{ newIndex: 0, oldIndex: 0 }]);
  assert.deepEqual(plan.removed, [1]);
});

test("empty lists on either side", () => {
  assert.deepEqual(diffKeys([], []), { order: [], removed: [], added: [] });
  assert.deepEqual(diffKeys([], ["a"]).added, [0]);
  assert.deepEqual(diffKeys(["a"], []).removed, [0]);
});

test("a sibling of another name in the middle keeps the pairs around it", () => {
  assert.deepEqual(alignNames(["P", "INPUT", "BUTTON"], ["UL", "INPUT", "BUTTON"]), [[1, 1], [2, 2]]);
});

test("a sibling that enters or leaves shifts the pairs after it", () => {
  assert.deepEqual(alignNames(["INPUT", "BUTTON", "P"], ["P", "INPUT", "BUTTON", "P"]), [[0, 1], [1, 2], [2, 3]]);
  assert.deepEqual(alignNames(["P", "INPUT", "BUTTON"], ["INPUT", "BUTTON"]), [[1, 0], [2, 1]]);
});

test("two changes in one render keep what is between them", () => {
  assert.deepEqual(alignNames(["P", "INPUT", "B"], ["UL", "INPUT", "P"]), [[1, 1]]);
});

test("siblings of the same name pair by position, and an empty side pairs nothing", () => {
  assert.deepEqual(alignNames(["LI", "LI"], ["LI", "LI", "LI"]), [[0, 0], [1, 1]]);
  assert.deepEqual(alignNames([], ["LI"]), []);
  assert.deepEqual(alignNames(["LI"], []), []);
});
