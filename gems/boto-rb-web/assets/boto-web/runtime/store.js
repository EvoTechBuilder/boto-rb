// The states kept in the browser (store: :local, :session or :cookie): restored on mount, saved on each change.

import { hydrate, dehydrate } from "../template/hydrate.js";

// Same as Boto::Component::Store::COOKIE_MAX_AGE on the server: a cookie the browser keeps for a year.
const COOKIE_MAX_AGE = 365 * 24 * 60 * 60;

// The JSON kind each scalar type reads; a type not listed (decimal, date...) is left to the server to decide.
const FITS = {
  string: (json) => typeof json === "string",
  integer: (json) => Number.isInteger(json),
  float: (json) => typeof json === "number",
  boolean: (json) => typeof json === "boolean",
};

const fits = (type, json) => !FITS[type] || FITS[type](json);

// A key the storage cannot read (or holds no JSON for) gives undefined, and the state keeps its value.
function readJson(area, key) {
  try {
    const raw = area.getItem(key);
    return raw === null ? undefined : JSON.parse(raw);
  } catch {
    return undefined;
  }
}

// A stored value that fits its type is set on the scope, so the next exchange sends it as a changed state.
// A cookie gives null here: the server read it on this request, so the scope already holds it.
export function restoreStores(stores, types, scope, areas) {
  for (const [name, { store, key }] of Object.entries(stores)) {
    const json = readJson(areas[store], key);
    if (json !== undefined && fits(types[name], json)) scope.$[name] = hydrate(types[name], json);
  }
}

// A full or blocked storage keeps the value in memory only: the page still works.
export function saveStores(stores, types, scope, areas) {
  for (const [name, { store, key }] of Object.entries(stores)) {
    try {
      areas[store].setItem(key, JSON.stringify(dehydrate(types[name], scope.$[name])));
    } catch {
      // The value stays in the scope.
    }
  }
}

// The cookie of a state, as the server reads it: the raw string, not JSON. Null expires it.
// shortcut: the path is always "/" (the server's PageCookies default), not the page's path; upgrade: a per-page path.
export function cookieArea(doc, loc) {
  const secure = loc.protocol === "https:" ? "; Secure" : "";
  return {
    getItem: () => null,
    setItem(name, json) {
      const value = JSON.parse(json);
      doc.cookie = value === null
        ? `${name}=; path=/; max-age=0`
        : `${name}=${encodeURIComponent(String(value))}; path=/; max-age=${COOKIE_MAX_AGE}; SameSite=Lax${secure}`;
    },
  };
}

export const browserAreas = () => ({
  local: globalThis.localStorage,
  session: globalThis.sessionStorage,
  cookie: cookieArea(globalThis.document, globalThis.location),
});
