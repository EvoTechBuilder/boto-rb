// Display helpers, the browser's copy of lib/boto/web/helpers.rb: keep the rules in step.

import { D } from "./decimal.js";
import { R } from "./ruby.js";

function number(value, { precision = 0 } = {}) {
  const text = D.toString(D.from(value), precision);
  const sign = text.startsWith("-") ? "-" : "";
  const [whole, fraction = ""] = text.replace("-", "").split(".");
  const grouped = whole.replace(/\B(?=(\d{3})+(?!\d))/g, ".");
  if (precision === 0) return `${sign}${grouped}`;

  return `${sign}${grouped},${fraction.padEnd(precision, "0")}`;
}

const currency = (value) => `R$ ${number(value, { precision: 2 })}`;

// Dates and times arrive as the ISO text of the snapshot: the wall clock is cut as written, as strftime reads it.
const date = (value) => R.str(value).slice(0, 10);

const time = (value) => R.str(value).slice(11, 16);

const pluralize = (count, word) => `${R.str(count)} ${count === 1 ? word : `${word}s`}`;

// Counts characters, not UTF-16 units, as Ruby's String#length does.
function truncate(text, { length = 30 } = {}) {
  const chars = [...R.str(text)];
  return chars.length > length ? `${chars.slice(0, length - 3).join("")}...` : text;
}

export const H = Object.freeze({ number, currency, date, time, pluralize, truncate });
