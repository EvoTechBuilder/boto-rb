// A type is a name ("decimal", "string"...), { list: T } or { schema: { field: T } }; an unknown type passes through.

import { D } from "./decimal.js";

function eachField(schema, value, fn) {
  return Object.fromEntries(Object.entries(value).map(([key, item]) => [key, fn(schema[key], item)]));
}

export function hydrate(type, json) {
  if (json === null || json === undefined) return null;
  if (type === "decimal") return D.from(json);
  if (typeof type !== "object" || type === null) return json;
  if (type.list) return json.map((item) => hydrate(type.list, item));

  return eachField(type.schema, json, hydrate);
}

export function dehydrate(type, value) {
  if (value === null || value === undefined) return null;
  if (type === "decimal") return D.toString(value);
  if (typeof type !== "object" || type === null) return value;
  if (type.list) return value.map((item) => dehydrate(type.list, item));

  return eachField(type.schema, value, dehydrate);
}
