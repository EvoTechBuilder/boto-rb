import { test } from "node:test";
import assert from "node:assert/strict";
import { deltas } from "../../../assets/boto-web/dom/flip.js";

// Elements are plain objects here: the maps are keyed by element, so any value works as a key.
const a = { name: "a" };
const b = { name: "b" };
const c = { name: "c" };

test("deltas gives the move only to elements whose position changed", () => {
  const before = new Map([[a, { left: 0, top: 0 }], [b, { left: 0, top: 40 }], [c, { left: 0, top: 80 }]]);
  const after = new Map([[a, { left: 0, top: 0 }], [b, { left: 0, top: 0 }], [c, { left: 10, top: 80 }]]);

  const moves = deltas(before, after);

  assert.deepEqual([...moves.keys()], [b, c]);
  assert.deepEqual(moves.get(b), { dx: 0, dy: 40 });
  assert.deepEqual(moves.get(c), { dx: -10, dy: 0 });
});

test("deltas ignores elements that are new (no before rect)", () => {
  const before = new Map([[a, { left: 5, top: 5 }]]);
  const after = new Map([[a, { left: 5, top: 5 }], [b, { left: 1, top: 1 }]]);

  assert.equal(deltas(before, after).size, 0);
});
