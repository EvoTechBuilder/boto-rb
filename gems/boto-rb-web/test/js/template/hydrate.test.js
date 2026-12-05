import { test } from "node:test";
import assert from "node:assert/strict";
import { hydrate, dehydrate } from "../../../assets/boto-web/template/hydrate.js";
import { D } from "../../../assets/boto-web/template/decimal.js";

const cart = { list: { schema: { id: "integer", name: "string", price: "decimal" } } };

test("a decimal string becomes a decimal, and back to its text", () => {
  const value = hydrate("decimal", "12.50");
  assert.deepEqual(value, D.from("12.50"));
  assert.equal(dehydrate("decimal", value), "12.50");
});

test("lists and schemas convert their decimals recursively", () => {
  const json = [{ id: 1, name: "Pão", price: "12.5" }];
  const items = hydrate(cart, json);

  assert.deepEqual(items, [{ id: 1, name: "Pão", price: D.from("12.5") }]);
  assert.deepEqual(dehydrate(cart, items), [{ id: 1, name: "Pão", price: "12.5" }]);
});

test("nil stays null and the scalars pass through", () => {
  assert.equal(hydrate("decimal", null), null);
  assert.equal(hydrate("boolean", true), true);
  assert.equal(hydrate("date", "2026-12-04"), "2026-12-04");
  assert.equal(dehydrate(cart, null), null);
});

test("a schema field the type does not name passes through", () => {
  assert.deepEqual(hydrate({ schema: { a: "integer" } }, { a: 1, extra: "x" }), { a: 1, extra: "x" });
});
