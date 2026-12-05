import { test } from "node:test";
import assert from "node:assert/strict";
import { classesOf, longestMs } from "../../../assets/boto-web/dom/animate.js";

test("longestMs reads CSS times in ms and seconds, and the longest counts", () => {
  assert.equal(longestMs("200ms"), 200);
  assert.equal(longestMs("0.2s"), 200);
  assert.equal(longestMs("0.2s, 300ms"), 300);
  assert.equal(longestMs("", undefined), 0);
  assert.equal(longestMs("0s", "1.5s"), 1500);
});

test("classesOf splits on any whitespace and skips empty parts", () => {
  assert.deepEqual(classesOf("  transition  duration-200\tfade-in "), ["transition", "duration-200", "fade-in"]);
  assert.deepEqual(classesOf(undefined), []);
});
