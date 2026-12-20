// The HTML the browser writes, with the same spacing, quotes and omissions as lib/boto/web/html.rb.

import { R } from "./ruby.js";

const ESCAPES = { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" };
const LOCALS_ESCAPES = { "'": "&#39;", "&": "&amp;", "<": "&lt;", ">": "&gt;" };
const URL_ATTRIBUTES = ["href", "src", "action", "formaction", "poster", "xlink:href"];
const UNSAFE_URL = /^(?:javascript|vbscript|data):/i;
const IMAGE_DATA_URL = /^data:image\//i;

const isNil = (x) => x === null || x === undefined;

export const str = (x) => R.str(x);

export const esc = (x) => str(x).replace(/[&<>"']/g, (c) => ESCAPES[c]);

// The browser drops control characters and spaces before reading the scheme ("\u0001javascript:" runs).
// data:image/ is only allowed in src.
const unsafeUrl = (name, value) => {
  const url = str(value).replace(/[\x00-\x20]/g, "");
  return UNSAFE_URL.test(url) && !(name === "src" && IMAGE_DATA_URL.test(url));
};

export function attr(name, value) {
  if (isNil(value) || value === false) return "";
  if (URL_ATTRIBUTES.includes(name) && unsafeUrl(name, value)) return "";

  return ` ${name}="${esc(value)}"`;
}

export const boolAttr = (name, value) => (R.t(value) ? ` ${name}` : "");

export function classAttr(staticText, pairs) {
  const classes = [staticText, ...pairs.filter(([, on]) => R.t(on)).map(([name]) => name)]
    .filter((x) => !isNil(x))
    .flatMap((x) => String(x).split(/\s+/).filter(Boolean));

  return classes.length === 0 ? "" : ` class="${esc(classes.join(" "))}"`;
}

export function styleAttr(staticText, pairs) {
  const declarations = [
    isNil(staticText) ? null : staticText.trim(),
    ...pairs.filter(([, value]) => !isNil(value) && value !== false).map(([name, value]) => `${name}: ${str(value)};`),
  ]
    .filter((declaration) => !isNil(declaration) && declaration !== "")
    .map((declaration) => (declaration.endsWith(";") ? declaration : `${declaration};`));

  return declarations.length === 0 ? "" : ` style="${esc(declarations.join(" "))}"`;
}

export function localsAttr(locals) {
  if (Object.keys(locals).length === 0) return "";

  const json = JSON.stringify(plain(locals));
  return ` data-locals='${json.replace(/['&<>]/g, (c) => LOCALS_ESCAPES[c])}'`;
}

// Decimals become their text, as the server's JSON does, before the locals are written.
function plain(value) {
  if (R.isDecimal(value)) return str(value);
  if (Array.isArray(value)) return value.map(plain);
  if (value !== null && typeof value === "object") {
    return Object.fromEntries(Object.entries(value).map(([key, item]) => [key, plain(item)]));
  }
  return value;
}
