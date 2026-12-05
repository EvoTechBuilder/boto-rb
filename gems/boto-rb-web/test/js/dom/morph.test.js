import assert from "node:assert/strict";
import { test } from "node:test";
import { identities, isFrozen } from "../../../assets/boto-web/dom/morph.js";

// The FROZEN selector is a list of attribute selectors: a fake matches each part against the element's own attributes.
const element = (...attributes) => ({
  matches: (selector) => selector.split(", ").some((part) => attributes.includes(part)),
});

test("a hook element keeps its interior, as a component does", () => {
  assert.equal(isFrozen(element("[data-hook]")), true);
  assert.equal(isFrozen(element("[data-component]")), true);
});

test("a plain element is morphed inside", () => {
  assert.equal(isFrozen(element()), false);
});

const view = (component) => ({
  hasAttribute: (name) => name === "data-component",
  dataset: { component },
});

test("a view's identity includes its component, so two views of different components never match", () => {
  const [cart] = identities([view("Cart")]);
  const [store] = identities([view("Store")]);

  assert.equal(cart, "component:Cart:#0");
  assert.notEqual(cart, store);
});
