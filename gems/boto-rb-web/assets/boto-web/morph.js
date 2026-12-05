// Applies the render to root's interior. A node that matches is reused and only updated, never replaced.
// Components, server blocks and hooks keep their interior: the render brings only their attributes.

import { diffKeys } from "./keyed.js";
import { enter, leave } from "./animate.js";
import { measure, play } from "./flip.js";
import { syncAttributes, syncProps } from "./sync.js";

const FROZEN = "[data-component], boto-block, [data-hook], [data-leaving]";

// The component an element belongs to: a child's own tag belongs to the component around it.
export const ownerOf = (el) =>
  (el.hasAttribute("data-component") ? el.parentElement : el)?.closest("[data-component]") ?? null;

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
  placeInOrder(parent, result);
  for (const node of dropped) if (!isLeaving(node)) node.remove();
  for (const node of newNodes) if (!partner.has(node)) enterTree(node);
}

// The old node each new node reuses: keyed nodes by identity, the others by position and tag name.
function pairs(oldNodes, newNodes) {
  const partner = new Map();
  const oldKeyed = oldNodes.filter(isKeyed);
  const newKeyed = newNodes.filter(isKeyed);
  for (const { newIndex, oldIndex } of diffKeys(identities(oldKeyed), identities(newKeyed)).order) {
    if (oldIndex !== null) partner.set(newKeyed[newIndex], oldKeyed[oldIndex]);
  }

  const oldPlain = oldNodes.filter((node) => !isKeyed(node));
  newNodes.filter((node) => !isKeyed(node)).forEach((node, i) => {
    const old = oldPlain[i];
    if (old && old.nodeName === node.nodeName) partner.set(node, old);
  });
  return partner;
}

// A data-key is the identity; a component is its path and a block its id, numbered when repeated (an each).
function identities(nodes) {
  const seen = new Map();
  return nodes.map((el) => {
    if (el.hasAttribute("data-key")) return `key:${el.dataset.key}`;
    const base = el.hasAttribute("data-component") ? `component:${el.dataset.path}` : `block:${el.dataset.block}`;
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
  if (old.matches(FROZEN)) return;
  reconcile(old, node);
  syncProps(old, node);
}

// Puts the nodes in order with the fewest moves; leaving nodes keep their place until they are gone.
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

// The keyed elements this morph moves: not leaving, and not inside a component, block or hook.
function keyedOf(root) {
  return [...root.querySelectorAll("[data-key]")].filter((el) => !el.hasAttribute("data-leaving") && !frozenAbove(root, el));
}

function frozenAbove(root, el) {
  for (let p = el.parentElement; p && p !== root; p = p.parentElement) if (p.matches(FROZEN)) return true;
  return false;
}

const isElement = (node) => node.nodeType === 1;
const isLeaving = (node) => isElement(node) && node.hasAttribute("data-leaving");
const isKeyed = (node) =>
  isElement(node) && (node.hasAttribute("data-key") || node.hasAttribute("data-component") || node.localName === "boto-block");
