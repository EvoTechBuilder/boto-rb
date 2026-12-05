import { test } from "node:test";
import assert from "node:assert/strict";
import { signal, computed, effect, batch } from "../../../assets/boto-web/runtime/signals.js";

test("effect runs now and again when its dependency changes", () => {
  const count = signal(1);
  const seen = [];
  effect(() => seen.push(count.value));
  count.value = 2;
  assert.deepEqual(seen, [1, 2]);
});

test("writing the same value does not notify", () => {
  const count = signal(1);
  let runs = 0;
  effect(() => {
    count.value;
    runs++;
  });
  count.value = 1;
  assert.equal(runs, 1);
});

test("computed recomputes only when its dependency changes", () => {
  const base = signal(2);
  let calls = 0;
  const double = computed(() => {
    calls++;
    return base.value * 2;
  });
  assert.equal(double.value, 4);
  assert.equal(double.value, 4);
  assert.equal(calls, 1);

  base.value = 2;
  assert.equal(calls, 1);

  base.value = 3;
  assert.equal(calls, 1, "lazy: not read yet");
  assert.equal(double.value, 6);
  assert.equal(calls, 2);
});

test("effect that reads a computed runs when the computed changes", () => {
  const base = signal(1);
  const triple = computed(() => base.value * 3);
  const seen = [];
  effect(() => seen.push(triple.value));
  base.value = 2;
  assert.deepEqual(seen, [3, 6]);
});

test("batch runs the effect once at the end", () => {
  const a = signal(1);
  const b = signal(2);
  let runs = 0;
  effect(() => {
    a.value + b.value;
    runs++;
  });
  batch(() => {
    a.value = 10;
    b.value = 20;
  });
  assert.equal(runs, 2);
});

test("dispose stops the effect", () => {
  const count = signal(1);
  let runs = 0;
  const dispose = effect(() => {
    count.value;
    runs++;
  });
  dispose();
  count.value = 2;
  assert.equal(runs, 1);
});
