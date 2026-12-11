import assert from "node:assert/strict";
import { test } from "node:test";
import { contentOf, isFrozen, morph, ownerOf, reconcileContent } from "../../../assets/boto-web/dom/morph.js";

// A tiny DOM with only what the morph reads: tree links, attributes, closest, matches and text nodes.
const detach = (child) => {
  const list = child.parentNode?.childNodes ?? [];
  if (list.includes(child)) list.splice(list.indexOf(child), 1);
  child.parentNode = null;
};

const descendants = (el) => el.childNodes.flatMap((child) => [child, ...descendants(child)]);

function node(props, parent = null) {
  const attributes = props.attributes ?? {};
  const el = {
    nodeType: 1,
    childNodes: [],
    parentNode: null,
    dataset: {},
    ...props,
    get parentElement() {
      return this.parentNode;
    },
    get firstChild() {
      return this.childNodes[0] ?? null;
    },
    get nextSibling() {
      const list = this.parentNode?.childNodes ?? [];
      return list[list.indexOf(this) + 1] ?? null;
    },
    hasAttribute: (name) => name in attributes,
    get attributes() {
      return Object.entries(attributes).map(([name, value]) => ({ name, value }));
    },
    getAttribute: (name) => attributes[name] ?? null,
    setAttribute: (name, value) => (attributes[name] = value),
    removeAttribute: (name) => delete attributes[name],
    matches: (selector) =>
      selector.split(", ").some((part) => (part.startsWith("[") ? part.slice(1, -1) in attributes : part === props.localName)),
    closest(selector) {
      for (let cur = this; cur; cur = cur.parentNode) if (cur.matches(selector)) return cur;
      return null;
    },
    querySelectorAll(selector) {
      return descendants(this).filter((child) => child.matches(selector));
    },
    insertBefore(child, ref) {
      detach(child);
      child.parentNode = this;
      this.childNodes.splice(ref ? this.childNodes.indexOf(ref) : this.childNodes.length, 0, child);
    },
    remove: () => detach(el),
  };
  if (parent) parent.insertBefore(el, null);
  return el;
}

const element = (localName, parent = null, attributes = {}) =>
  node({ localName, nodeName: localName.toUpperCase(), attributes }, parent);
const text = (nodeValue, parent = null) => node({ nodeType: 3, nodeName: "#text", nodeValue }, parent);

// The view renders the child with a content of its own: the child's template holds the boto-content.
function tree() {
  const view = element("div", null, { "data-component": "" });
  const child = element("boto-x", view, { "data-component": "" });
  const own = element("span", child);
  const content = element("boto-content", child);
  const inner = element("p", content);
  const grandchild = element("boto-y", content, { "data-component": "" });
  return { view, child, own, content, inner, grandchild };
}

test("an element in a child's content belongs to the parent that passed it", () => {
  const { view, child, content, inner, grandchild } = tree();

  assert.equal(ownerOf(inner), view);
  assert.equal(ownerOf(content), view);
  assert.equal(ownerOf(grandchild), view);
  assert.equal(ownerOf(child), view);
});

test("an element of the child's own template belongs to the child", () => {
  const { child, own } = tree();

  assert.equal(ownerOf(own), child);
});

test("the content of a child is its own boto-content, not a grandchild's", () => {
  const { child, content } = tree();

  assert.equal(contentOf(child), content);
});

test("a boto-content keeps its interior, as a component does", () => {
  const { content } = tree();

  assert.equal(isFrozen(content), true);
});

test("the parent's redraw brings the new text of the child's content", () => {
  const { child, content } = tree();
  text("old", content);
  const fresh = element("boto-x", null, { "data-component": "" });
  const freshContent = element("boto-content", fresh);
  text("new", freshContent);

  reconcileContent(child, fresh);

  assert.deepEqual(content.childNodes.map((n) => n.nodeValue), ["new"]);
});

test("the child's own redraw keeps the content the parent passed", () => {
  const { child, content } = tree();
  text("kept", content);
  const before = [...content.childNodes];
  const fragment = node({ nodeType: 11 });
  element("span", fragment);
  element("boto-content", fragment);
  child.ownerDocument = { createElement: () => ({ content: fragment }) };

  morph(child, "");

  assert.equal(content.childNodes.length, before.length);
  before.forEach((el, i) => assert.equal(content.childNodes[i], el));
});
