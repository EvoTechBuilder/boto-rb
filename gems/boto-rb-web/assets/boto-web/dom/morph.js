// Applies the render to root's interior. A node that matches is reused and only updated, never replaced.
// Components, server blocks and hooks keep their interior: the render brings only their attributes.

import { alignNames, diffKeys } from "./keyed.js";
import { enter, leave } from "./animate.js";
import { measure, play } from "./flip.js";
import { syncAttributes, syncProps } from "./sync.js";

const FROZEN = "[data-component], boto-block, [data-hook], [data-leaving], boto-content";
const OWNER = "[data-component], boto-content";

// A frozen element keeps its interior: the render brings only its attributes.
export const isFrozen = (el) => el.matches(FROZEN);

// The content a parent passes to a child is in the child's boto-content, so its elements belong to the parent.
export function ownerOf(el) {
  if (!el) return null;
  if (el.localName === "boto-content") return ownerOf(el.closest("[data-component]"));
  const owner = (el.hasAttribute("data-component") ? el.parentElement : el)?.closest(OWNER) ?? null;
  return owner?.localName === "boto-content" ? ownerOf(owner) : owner;
}

export function morph(root, html) {
  const fresh = root.ownerDocument.createElement("template");
  fresh.innerHTML = html;
  const before = measure(keyedOf(root));
  reconcile(root, fresh.content);
  play(before, keyedOf(root));
}

function reconcile(parent, source) {
  const oldNodes = [...parent.childNodes].filter((node) => !isLeaving(node));
  const newNodes = [...source.childNodes];
  const partner = pairs(oldNodes, newNodes);

  const result = newNodes.map((node) => {
    const old = partner.get(node);
    if (!old) return node;
    update(old, node);
    return old;
  });
  const kept = new Set(result);
  const dropped = oldNodes.filter((node) => !kept.has(node));

  for (const node of dropped) if (isElement(node) && node.hasAttribute("data-leave")) leave(node);
  // Removed before the placing: a kept node is then already in its place, and a field that moves loses its focus.
  for (const node of dropped) if (!isLeaving(node)) node.remove();
  placeInOrder(parent, result);
  for (const node of newNodes) if (!partner.has(node)) enterTree(node);
}

function pairs(oldNodes, newNodes) {
  const partner = new Map();
  const oldKeyed = oldNodes.filter(isKeyed);
  const newKeyed = newNodes.filter(isKeyed);
  for (const { newIndex, oldIndex } of diffKeys(identities(oldKeyed), identities(newKeyed)).order) {
    if (oldIndex !== null) partner.set(newKeyed[newIndex], oldKeyed[oldIndex]);
  }

  const oldPlain = oldNodes.filter((node) => !isKeyed(node));
  const newPlain = newNodes.filter((node) => !isKeyed(node));
  for (const [oldIndex, newIndex] of alignNames(oldPlain.map(nameOf), newPlain.map(nameOf))) {
    partner.set(newPlain[newIndex], oldPlain[oldIndex]);
  }
  return partner;
}

// A data-key is the identity; a component is its name and path and a block its id, numbered when repeated (an each).
export function identities(nodes) {
  const seen = new Map();
  return nodes.map((el) => {
    if (el.hasAttribute("data-key")) return `key:${el.dataset.key}`;
    const base = el.hasAttribute("data-component")
      ? `component:${el.dataset.component}:${el.dataset.path ?? ""}`
      : `block:${el.dataset.block}`;
    const count = seen.get(base) ?? 0;
    seen.set(base, count + 1);
    return `${base}#${count}`;
  });
}

function update(old, node) {
  if (!isElement(old)) {
    if (old.nodeValue !== node.nodeValue) old.nodeValue = node.nodeValue;
    return;
  }
  syncAttributes(old, node);
  if (isFrozen(old)) {
    if (old.hasAttribute("data-component")) reconcileContent(old, node);
    return;
  }
  reconcile(old, node);
  syncProps(old, node);
}

// The parent's redraw brings the new content of its child; the child's own redraw keeps it.
export function reconcileContent(component, fresh) {
  const content = contentOf(component);
  const next = contentOf(fresh);
  if (content && next) reconcile(content, next);
}

export const contentOf = (component) =>
  [...component.querySelectorAll("boto-content")].find((el) => el.closest("[data-component]") === component);

function placeInOrder(parent, nodes) {
  let cursor = parent.firstChild;
  for (const node of nodes) {
    while (cursor && isLeaving(cursor)) cursor = cursor.nextSibling;
    if (cursor === node) cursor = cursor.nextSibling;
    else parent.insertBefore(node, cursor);
  }
}

function enterTree(node) {
  if (!isElement(node)) return;
  for (const el of [node, ...node.querySelectorAll("[data-enter]")]) enter(el);
}

function keyedOf(root) {
  return [...root.querySelectorAll("[data-key]")].filter((el) => !el.hasAttribute("data-leaving") && !frozenAbove(root, el));
}

function frozenAbove(root, el) {
  for (let p = el.parentElement; p && p !== root; p = p.parentElement) if (isFrozen(p)) return true;
  return false;
}

// A [(model)] field only matches the field of the same state.
const nameOf = (node) => (isElement(node) ? `${node.nodeName}:${node.dataset.model ?? ""}` : node.nodeName);
const isElement = (node) => node.nodeType === 1;
const isLeaving = (node) => isElement(node) && node.hasAttribute("data-leaving");
const isKeyed = (node) =>
  isElement(node) && (node.hasAttribute("data-key") || node.hasAttribute("data-component") || node.localName === "boto-block");
