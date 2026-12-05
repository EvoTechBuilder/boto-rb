// Brings an existing element to the rendered one: attributes always, form properties only when they differ.

// data-snapshot is the runtime's (the server's token), never the render's.
const OWN_ATTRIBUTES = ["data-snapshot"];

export function syncAttributes(target, source) {
  for (const { name } of [...target.attributes]) {
    if (!OWN_ATTRIBUTES.includes(name) && !source.hasAttribute(name)) target.removeAttribute(name);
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
    syncSelect(target, source.value);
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

// The index of the option with the render's value, or -1 (no option shown), as assigning select.value does.
export function selectedIndexFor(options, value) {
  return [...options].findIndex((option) => option.value === value);
}

function writeValue(el, value) {
  const focused = el.ownerDocument.activeElement === el && typeof el.selectionStart === "number";
  const selection = focused ? [el.selectionStart, el.selectionEnd] : null;
  el.value = value;
  if (selection) el.setSelectionRange(...selection);
}
