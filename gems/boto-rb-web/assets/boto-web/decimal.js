// Exact decimal for money: the value is `v / 10^s`, with `v` a BigInt and `s` the scale.
// No division: an exact quotient is not always a finite decimal, so it stays on the server.

const PATTERN = /^([+-]?)(\d+)(?:\.(\d+))?$/;

const abs = (n) => (n < 0n ? -n : n);
const pow10 = (n) => 10n ** BigInt(n);
const make = (v, s) => Object.freeze({ v, s });

function parse(text) {
  const match = PATTERN.exec(text);
  if (!match) throw new TypeError(`invalid decimal: ${text}`);
  const [, sign, int, frac = ""] = match;
  const v = BigInt(int + frac);
  return make(sign === "-" ? -v : v, frac.length);
}

// A number with a fraction already went through a float; accepting it would hide the error.
function from(x) {
  if (typeof x === "object" && x !== null && typeof x.v === "bigint") return x;
  if (typeof x === "number") {
    if (!Number.isSafeInteger(x)) throw new TypeError("not an exact decimal: pass a string");
    return make(BigInt(x), 0);
  }
  if (typeof x === "string") return parse(x);
  throw new TypeError("expected a string, an integer or a decimal");
}

// Aligns both scales to the larger one, so BigInts add and compare directly.
function align(a, b) {
  const s = Math.max(a.s, b.s);
  return [a.v * pow10(s - a.s), b.v * pow10(s - b.s), s];
}

function add(a, b) {
  const [x, y, s] = align(from(a), from(b));
  return make(x + y, s);
}

function sub(a, b) {
  const [x, y, s] = align(from(a), from(b));
  return make(x - y, s);
}

function mul(a, b) {
  const x = from(a);
  const y = from(b);
  return make(x.v * y.v, x.s + y.s);
}

function cmp(a, b) {
  const [x, y] = align(from(a), from(b));
  if (x === y) return 0;
  return x < y ? -1 : 1;
}

// Half up, away from zero (Ruby's BigDecimal ROUND_HALF_UP).
function roundHalfUp(v, digits) {
  const unit = pow10(digits);
  const magnitude = (abs(v) + unit / 2n) / unit;
  return v < 0n ? -magnitude : magnitude;
}

function format(v, s) {
  const digits = abs(v).toString().padStart(s + 1, "0");
  const sign = v < 0n ? "-" : "";
  const int = digits.slice(0, digits.length - s);
  if (s === 0) return sign + int;
  return `${sign}${int}.${digits.slice(digits.length - s)}`;
}

function toString(d, scale) {
  const x = from(d);
  if (scale === undefined) return format(x.v, x.s);
  if (scale >= x.s) return format(x.v * pow10(scale - x.s), scale);
  return format(roundHalfUp(x.v, x.s - scale), scale);
}

export const D = Object.freeze({
  from,
  add,
  sub,
  mul,
  cmp,
  eq: (a, b) => cmp(a, b) === 0,
  lt: (a, b) => cmp(a, b) < 0,
  gt: (a, b) => cmp(a, b) > 0,
  lte: (a, b) => cmp(a, b) <= 0,
  gte: (a, b) => cmp(a, b) >= 0,
  isZero: (a) => from(a).v === 0n,
  sum: (list) => list.reduce((total, x) => add(total, x), make(0n, 0)),
  toString,
});
