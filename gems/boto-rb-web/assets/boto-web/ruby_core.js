// Ruby semantics for the compiler's output: truthiness, equality, text and inclusion.
// The list methods are in ruby_lists.js; ruby.js joins both into R.

import { D } from "./decimal.js";

const isNil = (x) => x === null || x === undefined;
const isPlainObject = (x) => typeof x === "object" && x !== null && !Array.isArray(x);
export const isDecimal = (x) => typeof x === "object" && x !== null && typeof x.v === "bigint";

// Only nil and false are falsy in Ruby; 0 and "" are truthy.
export function t(x) {
  return !isNil(x) && x !== false;
}

// `a && b` and `a || b` give back one of the operands, as Ruby does; the right side runs only when needed.
export function and(a, b) {
  return t(a) ? b() : a;
}

export function or(a, b) {
  return t(a) ? a : b();
}

export function eq(a, b) {
  if (isNil(a) || isNil(b)) return isNil(a) && isNil(b);
  if (Array.isArray(a) || Array.isArray(b)) return eqList(a, b);
  if (isPlainObject(a) || isPlainObject(b)) return eqObject(a, b);
  return a === b;
}

function eqList(a, b) {
  return Array.isArray(a) && Array.isArray(b) && a.length === b.length && a.every((x, i) => eq(x, b[i]));
}

function eqObject(a, b) {
  if (!isPlainObject(a) || !isPlainObject(b)) return false;
  const keys = Object.keys(a);
  return keys.length === Object.keys(b).length && keys.every((k) => k in b && eq(a[k], b[k]));
}

// BigDecimal#to_s("F"): no trailing zeros, but at least one decimal digit (12.50 -> 12.5, 12 -> 12.0).
function decimalText(x) {
  const [whole, fraction = ""] = D.toString(x).split(".");
  return `${whole}.${fraction.replace(/0+$/, "") || "0"}`;
}

// Text of a value as interpolation shows it: nil is empty, a decimal reads as Ruby's to_s("F").
export function str(x) {
  if (isNil(x)) return "";
  if (isDecimal(x)) return decimalText(x);
  return String(x);
}

export function include(list, value) {
  return list.some((x) => eq(x, value));
}

export function strip(x) {
  return str(x).trim();
}

export function upcase(x) {
  return str(x).toUpperCase();
}

export function downcase(x) {
  return str(x).toLowerCase();
}

export function startWith(x, prefix) {
  return str(x).startsWith(str(prefix));
}

export function endWith(x, suffix) {
  return str(x).endsWith(str(suffix));
}
