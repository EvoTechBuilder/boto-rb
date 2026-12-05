import { test } from "node:test";
import assert from "node:assert/strict";
import { parseOn, matchesKey } from "../../../assets/boto-web/runtime/on.js";

const plain = { prevent: false, stop: false, keys: [], debounce: undefined };

test("a bare event names its handler", () => {
  assert.deepEqual(parseOn("click:h1"), [{ type: "click", handler: "h1", modifiers: plain }]);
});

test("several entries split on spaces, each with its own modifiers", () => {
  const [keyup, submit] = parseOn("keyup.enter:h2 submit.prevent:h3");
  assert.deepEqual(keyup, { type: "keyup", handler: "h2", modifiers: { ...plain, keys: ["enter"] } });
  assert.deepEqual(submit, { type: "submit", handler: "h3", modifiers: { ...plain, prevent: true } });
});

test("debounce takes the wait in milliseconds", () => {
  assert.deepEqual(parseOn("input.debounce.300:h4"), [
    { type: "input", handler: "h4", modifiers: { ...plain, debounce: 300 } },
  ]);
});

test("stop and prevent combine with keys", () => {
  const [entry] = parseOn("keydown.esc.stop.prevent:h5");
  assert.deepEqual(entry.modifiers, { prevent: true, stop: true, keys: ["esc"], debounce: undefined });
});

test("an entry without a handler is refused", () => {
  assert.throws(() => parseOn("click"), TypeError);
});

test("without key modifiers every key passes", () => {
  assert.equal(matchesKey(plain, "a"), true);
  assert.equal(matchesKey(plain, undefined), true);
});

test("enter and esc match the DOM key names", () => {
  const enter = { ...plain, keys: ["enter"] };
  const esc = { ...plain, keys: ["esc"] };
  assert.equal(matchesKey(enter, "Enter"), true);
  assert.equal(matchesKey(enter, "a"), false);
  assert.equal(matchesKey(esc, "Escape"), true);
  assert.equal(matchesKey(esc, "Enter"), false);
});
