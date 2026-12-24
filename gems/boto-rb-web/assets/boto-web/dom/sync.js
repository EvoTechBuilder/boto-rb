
// data-snapshot is the runtime's (the server's token), never the render's.
const OWN_ATTRIBUTES = ["data-snapshot"];

// showModal and close write the open of a dialog, which no template has: the page keeps the browser's.
const isOwn = (el, name) => OWN_ATTRIBUTES.includes(name) || (name === "open" && el.localName === "dialog");

export function syncAttributes(target, source) {
  for (const { name } of [...target.attributes]) {
    if (!isOwn(target, name) && !source.hasAttribute(name)) target.removeAttribute(name);
  }
  for (const { name, value } of [...source.attributes]) {
    if (target.getAttribute(name) !== value) target.setAttribute(name, value);
  }
}

// A value the user typed is replaced only when the render's value differs; a focused field keeps its cursor.
export function syncProps(target, source) {
  for (const prop of ["checked", "selected"]) {
    if (prop in source && target[prop] !== source[prop]) target[prop] = source[prop];
  }
  if (target.localName === "select" && "value" in source) {
    syncSelect(target, renderedSelectValue(source));
  } else if ("value" in source && target.value !== source.value) {
    writeValue(target, source.value);
  }
}

// The options are replaced and re-selected by the morph: the select shows the index the render's value gives.
// shortcut: a multiple select keeps only the first selected option, upgrade when multi-selects ship
export function syncSelect(select, value) {
  const index = selectedIndexFor(select.options, value);
  if (select.selectedIndex !== index) select.selectedIndex = index;
}

// The render writes the state as the select's value attribute, which the browser ignores when it parses the HTML:
// the parsed select's .value is its first option. The attribute is the state; without it, the render's selection.
function renderedSelectValue(source) {
  return source.getAttribute("value") ?? source.value;
}

export function selectedIndexFor(options, value) {
  return [...options].findIndex((option) => option.value === value);
}

function writeValue(el, value) {
  const focused = el.ownerDocument.activeElement === el && typeof el.selectionStart === "number";
  const selection = focused ? [el.selectionStart, el.selectionEnd] : null;
  el.value = value;
  if (selection) el.setSelectionRange(...selection);
}
