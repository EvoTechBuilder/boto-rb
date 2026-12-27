// Draws a button and a list over the native <select> next to it, which keeps the options, the value and the form.
// What it draws goes inside the hook's own element, the part of the page the morph does not touch.
const TYPING_MS = 500;
const GAP = 4;
const PAGE = 10;
const OPENING_KEYS = ["ArrowDown", "ArrowUp", "Home", "End", "PageDown", "PageUp", "Enter", " "];
const pickers = new WeakMap();
let count = 0;

export function mounted(element) {
  const select = element.parentElement.querySelector("select");
  if (select && !select.multiple) pickers.set(element, new Picker(element, select));
}

export function removed(element) {
  pickers.get(element)?.stop();
}

class Picker {
  constructor(element, select) {
    this.select = select;
    this.id = `ui-select-${++count}`;
    this.typed = "";
    this.button = make("button", {
      type: "button", class: "ui-select-button", role: "combobox",
      "aria-haspopup": "listbox", "aria-expanded": "false", "aria-controls": this.id,
    });
    this.list = make("div", { id: this.id, class: "ui-select-list", role: "listbox", popover: "auto" });
    element.append(this.button, this.list);
    this.button.popoverTargetElement = this.list;
    this.stopping = new AbortController();
    // The page redraws the <select> without an event: its options, its value and its aria-*.
    this.observer = new MutationObserver((records) => this.redraw(records));
    this.listen();
    this.drawList();
    this.drawButton();
  }

  listen() {
    const { signal } = this.stopping;
    const on = (target, type, run, capture = false) => target.addEventListener(type, run, { signal, capture });
    on(this.select, "focus", () => this.button.focus());
    on(this.select, "change", () => this.drawValue());
    on(document, "reset", () => setTimeout(() => this.drawValue()));
    on(this.button, "keydown", (event) => this.press(event));
    on(this.list, "mousedown", (event) => event.preventDefault());
    on(this.list, "mousemove", (event) => this.activate(this.itemAt(event.target), false));
    on(this.list, "click", (event) => this.pick(this.itemAt(event.target)));
    on(this.list, "beforetoggle", (event) => this.toggle(event.newState === "open"));
    on(this.list, "toggle", () => this.show());
    on(window, "resize", () => this.place());
    on(window, "scroll", (event) => event.target !== this.list && this.place(), true);
  }

  stop() {
    this.observer.disconnect();
    this.stopping.abort();
  }

  get isOpen() {
    return this.list.matches(":popover-open");
  }

  redraw(records) {
    if (records.some(({ target, type }) => target !== this.select || type === "childList")) this.drawList();
    this.drawButton();
  }

  drawList() {
    this.items = [];
    this.list.replaceChildren(...[...this.select.children].map((child) => this.node(child)).filter(Boolean));
  }

  // The <select> stays focusable by the browser's validation, which hands the focus to the button.
  drawButton() {
    this.observer.disconnect();
    this.select.tabIndex = -1;
    this.select.setAttribute("aria-hidden", "true");
    this.observer.observe(this.select, { attributes: true, childList: true, subtree: true, characterData: true });
    this.button.disabled = this.select.matches(":disabled");
    for (const name of ["aria-invalid", "aria-describedby"]) copy(this.select, this.button, name);
    this.drawName();
    this.drawValue();
  }

  drawName() {
    const label = this.select.labels[0];
    if (label) label.id ||= `${this.id}-label`;
    for (const element of [this.button, this.list]) {
      copy(this.select, element, "aria-label");
      copy(this.select, element, "aria-labelledby");
      if (label) element.setAttribute("aria-labelledby", label.id);
    }
  }

  drawValue() {
    const chosen = this.select.selectedOptions[0];
    this.button.textContent = chosen?.label ?? "";
    this.button.toggleAttribute("data-empty", !this.select.value);
    for (const { node, option } of this.items) node.setAttribute("aria-selected", String(option === chosen));
    if (this.isOpen) this.activate(this.items.find(({ option }) => option === this.active?.option) ?? this.first());
  }

  node(child) {
    if (child.localName === "option") return this.item(child);
    if (child.localName === "hr") return make("div", { class: "ui-select-line", role: "presentation" });
    return child.localName === "optgroup" ? this.group(child) : null;
  }

  group(child) {
    const node = make("div", { role: "group", "aria-label": child.label });
    const title = make("div", { class: "ui-select-label", "aria-hidden": "true" });
    title.textContent = child.label;
    node.append(title, ...[...child.querySelectorAll("option")].map((option) => this.item(option)));
    return node;
  }

  item(option) {
    const node = make("div", { id: `${this.id}-${option.index}`, class: "ui-select-item", role: "option" });
    node.textContent = option.label;
    if (option.matches(":disabled")) node.setAttribute("aria-disabled", "true");
    this.items.push({ node, option });
    return node;
  }

  enabled() {
    return this.items.filter(({ option }) => !option.matches(":disabled"));
  }

  first() {
    const items = this.enabled();
    return items.find(({ option }) => option.selected) ?? items[0] ?? null;
  }

  itemAt(target) {
    const node = target.closest("[role=option]");
    return this.enabled().find((item) => item.node === node);
  }

  // beforetoggle is synchronous: a key pressed right after the one that opens finds the item ready.
  toggle(open) {
    this.typed = "";
    this.button.setAttribute("aria-expanded", String(open));
    this.list.style.minWidth = `${this.button.offsetWidth}px`;
    this.activate(open ? this.first() : null);
  }

  // Safari does not focus a button on click, and the keys of the list are read there.
  show() {
    if (!this.isOpen) return;
    this.button.focus();
    this.place();
    this.active?.node.scrollIntoView({ block: "nearest" });
  }

  // Below the button, or above it when only there it fits better; never past the edges of the window.
  place() {
    if (!this.isOpen) return;
    const { style } = this.list;
    const box = this.button.getBoundingClientRect();
    const below = innerHeight - box.bottom - 2 * GAP;
    const above = box.top - 2 * GAP;
    style.maxHeight = "";
    const up = this.list.offsetHeight > below && above > below;
    style.maxHeight = `${Math.min(this.list.offsetHeight, up ? above : below)}px`;
    style.top = `${up ? box.top - this.list.offsetHeight - GAP : box.bottom + GAP}px`;
    style.left = `${Math.max(0, Math.min(box.left, innerWidth - this.list.offsetWidth))}px`;
  }

  activate(item, scroll = true) {
    if (item === undefined) return;
    this.active?.node.removeAttribute("data-active");
    this.active = item;
    if (!item) return this.button.removeAttribute("aria-activedescendant");
    item.node.setAttribute("data-active", "");
    this.button.setAttribute("aria-activedescendant", item.node.id);
    if (scroll) item.node.scrollIntoView({ block: "nearest" });
  }

  pick(item) {
    if (!item) return;
    this.list.hidePopover();
    if (item.option.selected) return;
    this.select.selectedIndex = item.option.index;
    for (const type of ["input", "change"]) this.select.dispatchEvent(new Event(type, { bubbles: true }));
  }

  press(event) {
    const { key } = event;
    if (event.ctrlKey || event.metaKey || event.altKey) return;
    if (key === "Tab" && this.isOpen) return this.pick(this.active);
    const letter = key.length === 1 && (key !== " " || this.typed !== "");
    if (!letter && !OPENING_KEYS.includes(key)) return;
    event.preventDefault();
    const wasOpen = this.isOpen;
    if (!wasOpen) this.list.showPopover();
    if (letter) return this.type(key.toLowerCase());
    if (wasOpen || key === "Home" || key === "End") this.command(key);
  }

  command(key) {
    if (key === "Enter" || key === " ") return this.pick(this.active);
    const items = this.enabled();
    const at = items.indexOf(this.active);
    const last = items.length - 1;
    const to = { ArrowDown: at + 1, ArrowUp: at - 1, PageDown: at + PAGE, PageUp: at - PAGE, Home: 0, End: last }[key];
    this.activate(items[Math.max(0, Math.min(to, last))]);
  }

  // The same letter again goes to the next item that starts with it, as in the native list.
  type(letter) {
    clearTimeout(this.timer);
    this.timer = setTimeout(() => (this.typed = ""), TYPING_MS);
    this.typed += letter;
    const repeated = [...this.typed].every((typed) => typed === letter);
    const items = this.enabled();
    const from = items.indexOf(this.active) + (repeated ? 1 : 0);
    const text = repeated ? letter : this.typed;
    const ordered = [...items.slice(from), ...items.slice(0, from)];
    this.activate(ordered.find(({ option }) => option.label.toLowerCase().startsWith(text)));
  }
}

function make(tag, attributes) {
  const element = document.createElement(tag);
  for (const [name, value] of Object.entries(attributes)) element.setAttribute(name, value);
  return element;
}

function copy(from, to, name) {
  if (from.hasAttribute(name)) to.setAttribute(name, from.getAttribute(name));
  else to.removeAttribute(name);
}
