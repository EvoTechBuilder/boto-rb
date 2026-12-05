import { test } from "node:test";
import assert from "node:assert/strict";
import { H } from "../../../assets/boto-web/template/helpers.js";
import { D } from "../../../assets/boto-web/template/decimal.js";

test("number groups thousands with dots and writes decimals with a comma", () => {
  assert.equal(H.number(D.from("1234.5"), { precision: 2 }), "1.234,50");
  assert.equal(H.number(D.from("-1234567")), "-1.234.567");
  assert.equal(H.number(12), "12");
});

test("number rounds half up, away from zero", () => {
  assert.equal(H.number(D.from("2.345"), { precision: 2 }), "2,35");
  assert.equal(H.number(D.from("-2.5")), "-3");
});

test("currency prefixes R$ and always shows two decimals", () => {
  assert.equal(H.currency(D.from("12.5")), "R$ 12,50");
  assert.equal(H.currency(0), "R$ 0,00");
});

test("pluralize adds an s unless the count is 1", () => {
  assert.equal(H.pluralize(2, "item"), "2 items");
  assert.equal(H.pluralize(1, "item"), "1 item");
});

test("truncate cuts at the length, with three dots, and counts characters", () => {
  assert.equal(H.truncate("abcdefghij", { length: 8 }), "abcde...");
  assert.equal(H.truncate("short"), "short");
  assert.equal(H.truncate("ááááá", { length: 4 }), "á...");
});

test("date keeps the day of the ISO text, and time the clock as it is written", () => {
  assert.equal(H.date("2026-12-05"), "2026-12-05");
  assert.equal(H.date("2026-12-05T23:30:00.000-03:00"), "2026-12-05");
  assert.equal(H.time("2026-12-05T14:30:00.000-03:00"), "14:30");
});
