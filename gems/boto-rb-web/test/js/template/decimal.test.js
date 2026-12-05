import { test } from "node:test";
import assert from "node:assert/strict";
import { D } from "../../../assets/boto-web/template/decimal.js";

test("0.1 + 0.2 is exactly 0.3", () => {
  assert.ok(D.eq(D.add(D.from("0.1"), D.from("0.2")), D.from("0.3")));
  assert.equal(D.toString(D.add("0.1", "0.2")), "0.3");
});

test("sum of three prices with scale 2", () => {
  const total = D.sum([D.from("19.90"), D.from("5.05"), D.from("0.05")]);
  assert.equal(D.toString(total), "25.00");
});

test("mul soma as escalas", () => {
  assert.equal(D.toString(D.mul("2.50", "3")), "7.50");
});

test("sub e negativos", () => {
  assert.equal(D.toString(D.sub("1.00", "2.50")), "-1.50");
  assert.equal(D.toString(D.mul("-2.5", "2")), "-5.0");
  assert.equal(D.toString(D.from("-0.5")), "-0.5");
});

test("comparisons", () => {
  assert.equal(D.cmp("1.10", "1.1"), 0);
  assert.equal(D.cmp("-3", "2.5"), -1);
  assert.equal(D.cmp("10", "9.99"), 1);
  assert.ok(D.lt("1.5", "2"));
  assert.ok(D.gt("2", "1.5"));
  assert.ok(D.lte("2", "2.00"));
  assert.ok(D.gte("2.00", "2"));
  assert.ok(D.isZero("0.00"));
  assert.ok(!D.isZero("0.01"));
});

test("toString without a scale keeps its own scale", () => {
  assert.equal(D.toString("19.90"), "19.90");
  assert.equal(D.toString("7"), "7");
});

test("toString with a scale rounds half up, away from zero", () => {
  assert.equal(D.toString("1.005", 2), "1.01");
  assert.equal(D.toString("1.004", 2), "1.00");
  assert.equal(D.toString("-1.005", 2), "-1.01");
  assert.equal(D.toString("-0.001", 2), "0.00");
});

test("toString with a larger scale pads with zeros", () => {
  assert.equal(D.toString("1.5", 3), "1.500");
  assert.equal(D.toString("4", 2), "4.00");
});

test("from refuses a number with a fraction", () => {
  assert.throws(() => D.from(0.1), TypeError);
  assert.throws(() => D.from(NaN), TypeError);
});

test("from accepts an integer and refuses invalid text", () => {
  assert.equal(D.toString(D.from(3)), "3");
  assert.throws(() => D.from("1,50"), TypeError);
  assert.throws(() => D.from(".5"), TypeError);
});

test("sum of an empty list is zero", () => {
  assert.equal(D.toString(D.sum([])), "0");
});
