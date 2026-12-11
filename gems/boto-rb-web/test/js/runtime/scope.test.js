import { test } from "node:test";
import assert from "node:assert/strict";
import { createScope } from "../../../assets/boto-web/runtime/scope.js";
import { effect } from "../../../assets/boto-web/runtime/signals.js";
import { D } from "../../../assets/boto-web/template/decimal.js";

const module = {
  types: {
    total: "decimal",
    items: { list: { schema: { id: "integer", price: "decimal" } } },
    coupon: "string",
    qty: "integer",
    on: "boolean",
    id: "integer",
  },
  computeds: { sum: ($) => D.sum($.items.map((item) => item.price)) },
};

const payload = {
  c: "Cart",
  i: { id: 7 },
  s: { total: "12.5", items: [{ id: 1, price: "10.5" }], coupon: null, qty: 2, on: false },
  t: 1,
};

const make = () => createScope({ module, payload });

test("states are hydrated by their types: decimals and lists of schemas", () => {
  const { $ } = make();
  assert.deepEqual($.total, D.from("12.5"));
  assert.deepEqual($.items, [{ id: 1, price: D.from("10.5") }]);
  assert.equal($.coupon, null);
});

test("inputs are read-only", () => {
  const { $ } = make();
  assert.equal($.id, 7);
  assert.throws(() => {
    $.id = 8;
  }, TypeError);
});

test("assigning a state marks it as changed, dehydrated by its type", () => {
  const scope = make();
  scope.$.coupon = "BLACK10";
  scope.$.total = D.from("3.0");
  assert.deepEqual(scope.changed(), { coupon: "BLACK10", total: "3.0" });
});

test("apply writes the server's states without marking them as changed", () => {
  const scope = make();
  scope.apply({ coupon: "SERVER", total: "20.00" });
  assert.equal(scope.$.coupon, "SERVER");
  assert.deepEqual(scope.$.total, D.from("20.00"));
  assert.deepEqual(scope.changed(), {});
});

test("apply with the current value does not notify, so a block refresh cannot loop", () => {
  const scope = make();
  let runs = 0;
  effect(() => {
    void scope.$.total;
    runs++;
  });
  scope.apply({ total: "12.5" });
  assert.equal(runs, 1);
  scope.apply({ total: "13.5" });
  assert.equal(runs, 2);
});

test("a computed follows the states it reads", () => {
  const scope = make();
  assert.equal(D.toString(scope.$.sum), "10.5");
  scope.apply({ items: [{ id: 1, price: "10.5" }, { id: 2, price: "4.25" }] });
  assert.equal(D.toString(scope.$.sum), "14.75");
});

test("pending is a signal per action name", () => {
  const scope = make();
  assert.equal(scope.$.$pending("apply_coupon"), false);
  scope.setPending("apply_coupon", true);
  assert.equal(scope.$.$pending("apply_coupon"), true);
  assert.equal(scope.$.$pending("checkout"), false);
  scope.setPending("apply_coupon", false);
  assert.equal(scope.$.$pending("apply_coupon"), false);
});

test("a model assignment takes the type of its state", () => {
  const scope = make();
  scope.setModel("qty", "7");
  scope.setModel("total", "3.50");
  scope.setModel("on", true);
  scope.setModel("coupon", "");
  assert.equal(scope.$.qty, 7);
  assert.deepEqual(scope.$.total, D.from("3.50"));
  assert.equal(scope.$.on, true);
  assert.equal(scope.$.coupon, null);
  // coupon was already null: the same value is not a change, so it is not marked.
  assert.deepEqual(scope.changed(), { qty: 7, total: "3.50", on: true });
});

test("a model with the value its state holds is not assigned again", () => {
  const scope = make();
  scope.setModel("qty", "2");
  assert.deepEqual(scope.changed(), {});
});

test("a decimal model reaches the parent as the text the child's state dehydrates to", () => {
  const child = make();
  const parent = make();
  child.$.total = D.from("3.25");
  parent.setModel("total", child.dehydrated("total"));
  assert.deepEqual(parent.$.total, D.from("3.25"));
});

test("setInputs writes a state the parent sends, as a change the server gets back", () => {
  const scope = make();
  assert.equal(scope.setInputs({ coupon: "SAVE" }), true);
  assert.equal(scope.$.coupon, "SAVE");
  assert.deepEqual(scope.changed(), { coupon: "SAVE" });
  assert.equal(scope.setInputs({ coupon: "SAVE" }), false);
});

test("a model null from a child reaches the state as null, even an integer one", () => {
  const scope = make();
  scope.setModel("qty", null);
  assert.equal(scope.$.qty, null);
  assert.deepEqual(scope.changed(), { qty: null });
});

test("a model text the type cannot read is skipped, not assigned", () => {
  const scope = make();
  scope.setModel("total", "1,5");
  scope.setModel("qty", "1.5");
  assert.deepEqual(scope.$.total, D.from("12.5"));
  assert.equal(scope.$.qty, 2);
  assert.deepEqual(scope.changed(), {});
});

test("settle clears the names that still hold the sent value and keeps the others", () => {
  const scope = make();
  scope.$.coupon = "BLACK10";
  scope.$.qty = 3;
  const sent = scope.changed();

  scope.$.qty = 4;
  scope.settle(sent);

  assert.deepEqual(scope.changed(), { qty: 4 });
});

test("typing during the action keeps the state in changed()", () => {
  const scope = make();
  scope.$.coupon = "BLACK10";
  const sent = scope.changed();

  scope.$.coupon = "BLACK20";
  scope.settle(sent);

  assert.deepEqual(scope.changed(), { coupon: "BLACK20" });
});

test("setInputs notifies the readers of an input only when its value changes", () => {
  const scope = make();
  let runs = 0;
  effect(() => {
    void scope.$.id;
    runs++;
  });

  assert.equal(scope.setInputs({ id: 7 }), false);
  assert.equal(scope.setInputs({ id: 8 }), true);

  assert.equal(scope.$.id, 8);
  assert.equal(runs, 2);
});

test("inputs() gives the inputs as the server dumps them", () => {
  const scope = make();
  scope.setInputs({ id: 9 });

  assert.deepEqual(scope.inputs(), { id: 9 });
});
