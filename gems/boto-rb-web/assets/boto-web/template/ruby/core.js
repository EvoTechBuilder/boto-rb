
import { D } from "../decimal.js";

const isNil = (x) => x === null || x === undefined;
const isPlainObject = (x) => typeof x === "object" && x !== null && !Array.isArray(x);
export const isDecimal = (x) => typeof x === "object" && x !== null && typeof x.v === "bigint";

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

// Integer#/ and Integer#%: the quotient rounds down and the remainder takes the divisor's sign.
export function div(a, b) {
  return Math.floor(a / nonZero(b));
}

export function mod(a, b) {
  return ((a % nonZero(b)) + b) % b;
}

function nonZero(b) {
  if (b === 0) throw new RangeError("divided by 0");
  return b;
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

// The same token the server writes in the page's <meta>; no document (or no meta) gives nil, as the server does.
export function csrf() {
  return globalThis.document?.querySelector('meta[name="csrf-token"]')?.content ?? null;
}
