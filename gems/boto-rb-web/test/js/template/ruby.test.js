import { test } from "node:test";
import assert from "node:assert/strict";
import { R } from "../../../assets/boto-web/template/ruby.js";
import { D } from "../../../assets/boto-web/template/decimal.js";

test("only nil and false are falsy", () => {
  assert.equal(R.t(0), true);
  assert.equal(R.t(""), true);
  assert.equal(R.t(null), false);
  assert.equal(R.t(undefined), false);
  assert.equal(R.t(false), false);
});

test("div and mod round toward negative infinity, as Ruby's Integer does", () => {
  assert.equal(R.div(7, 2), 3);
  assert.equal(R.div(-7, 2), -4);
  assert.equal(R.mod(7, 3), 1);
  assert.equal(R.mod(-7, 3), 2);
  assert.equal(R.mod(7, -3), -2);
  assert.throws(() => R.div(1, 0), /divided by 0/);
  assert.throws(() => R.mod(1, 0), /divided by 0/);
});

test("and and or give back an operand and run the right side only when needed", () => {
  assert.equal(R.and(0, () => "yes"), "yes");
  assert.equal(R.and(null, () => assert.fail("must not run")), null);
  assert.equal(R.or("a", () => assert.fail("must not run")), "a");
  assert.equal(R.or(false, () => "b"), "b");
});

test("eq compares lists and plain objects structurally", () => {
  assert.equal(R.eq([1, { a: "x" }], [1, { a: "x" }]), true);
  assert.equal(R.eq([1, 2], [2, 1]), false);
  assert.equal(R.eq({ a: 1 }, { a: 1, b: 2 }), false);
  assert.equal(R.eq({ a: [1] }, { a: [1] }), true);
});

test("eq treats null and undefined as the same nil", () => {
  assert.equal(R.eq(null, undefined), true);
  assert.equal(R.eq(null, 0), false);
  assert.equal(R.eq(1, "1"), false);
});

test("eq compares decimals by value", () => {
  assert.equal(R.eq(D.from("1.50"), D.from("1.50")), true);
  assert.equal(R.eq(D.from("1.5"), D.from("1.50")), false);
});

test("str turns nil into an empty string and a decimal into its text", () => {
  assert.equal(R.str(null), "");
  assert.equal(R.str(undefined), "");
  assert.equal(R.str(D.from("12.30")), "12.3");
  assert.equal(R.str(D.from("12")), "12.0");
  assert.equal(R.str(D.from("-0.10")), "-0.1");
  assert.equal(R.str(7), "7");
});

test("first and last of an empty list are null", () => {
  assert.equal(R.first([]), null);
  assert.equal(R.last([]), null);
  assert.equal(R.first([3, 4]), 3);
  assert.equal(R.last([3, 4]), 4);
});

test("find gives null when nothing matches", () => {
  assert.equal(R.find([1, 2], (x) => x > 5), null);
  assert.equal(R.find([1, 2], (x) => x > 1), 2);
});

test("sortBy is stable and does not mutate the list", () => {
  const list = [
    { name: "a", qty: 2 },
    { name: "b", qty: 1 },
    { name: "c", qty: 2 },
  ];
  const sorted = R.sortBy(list, (x) => x.qty);

  assert.deepEqual(sorted.map((x) => x.name), ["b", "a", "c"]);
  assert.deepEqual(list.map((x) => x.name), ["a", "b", "c"]);
  assert.notEqual(sorted, list);
});

test("list predicates use Ruby truthiness", () => {
  assert.equal(R.any([0, null], R.t), true);
  assert.equal(R.all([0, null], R.t), false);
  assert.equal(R.none([null, false], R.t), true);
  assert.deepEqual(R.select([1, null, 2], R.t), [1, 2]);
  assert.deepEqual(R.reject([1, null, 2], R.t), [null]);
  assert.equal(R.count([1, null, 2], R.t), 2);
});

test("sum of integers is zero for an empty list", () => {
  assert.equal(R.sum([]), 0);
  assert.equal(R.sum([1, 2, 3]), 6);
});

test("string helpers work on nil without throwing", () => {
  assert.equal(R.strip("  a  "), "a");
  assert.equal(R.upcase("ab"), "AB");
  assert.equal(R.downcase("AB"), "ab");
  assert.equal(R.startWith("abc", "ab"), true);
  assert.equal(R.endWith("abc", "bc"), true);
  assert.equal(R.strip(null), "");
});

test("include uses Ruby equality", () => {
  assert.equal(R.include([{ id: 1 }], { id: 1 }), true);
  assert.equal(R.include(["a"], "b"), false);
});

test("csrf reads the page's csrf meta, and gives nil without a document or the meta", () => {
  const meta = { content: "token-abc" };
  globalThis.document = { querySelector: (selector) => (selector === 'meta[name="csrf-token"]' ? meta : null) };
  try {
    assert.equal(R.csrf(), "token-abc");
    globalThis.document = { querySelector: () => null };
    assert.equal(R.csrf(), null);
  } finally {
    delete globalThis.document;
  }
  assert.equal(R.csrf(), null);
});
