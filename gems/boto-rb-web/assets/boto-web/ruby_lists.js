// Ruby's list methods for the compiler's output. Lists are plain JavaScript arrays.

import { t } from "./ruby_core.js";

function first(list) {
  return list.length > 0 ? list[0] : null;
}

function last(list) {
  return list.length > 0 ? list[list.length - 1] : null;
}

// The index goes second, as each_with_index gives it: the blocks of an each need it for their paths.
function map(list, fn) {
  return list.map((x, i) => fn(x, i));
}

function select(list, fn) {
  return list.filter((x) => t(fn(x)));
}

function reject(list, fn) {
  return list.filter((x) => !t(fn(x)));
}

function find(list, fn) {
  const found = list.find((x) => t(fn(x)));
  return found === undefined ? null : found;
}

function count(list, fn) {
  return select(list, fn).length;
}

function any(list, fn) {
  return list.some((x) => t(fn(x)));
}

function all(list, fn) {
  return list.every((x) => t(fn(x)));
}

function none(list, fn) {
  return !any(list, fn);
}

function sum(list) {
  return list.reduce((total, x) => total + x, 0);
}

function compare(a, b) {
  if (a < b) return -1;
  return a > b ? 1 : 0;
}

// Array.prototype.sort is stable, and the map pass keeps the input array untouched.
function sortBy(list, fn) {
  return list
    .map((item) => ({ item, key: fn(item) }))
    .sort((a, b) => compare(a.key, b.key))
    .map(({ item }) => item);
}

export { first, last, map, select, reject, find, count, any, all, none, sum, sortBy };
