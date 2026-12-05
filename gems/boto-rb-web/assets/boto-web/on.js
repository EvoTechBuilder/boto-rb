// Parses data-on ("click:h1 keyup.enter:h2 input.debounce.300:h3") and checks the key modifiers.

const DEFAULT_DEBOUNCE = 300;
const DIGITS = /^\d+$/;
const KEY_NAMES = { enter: "Enter", esc: "Escape" };

export function parseOn(text) {
  return text.trim().split(/\s+/).map(parseEntry);
}

function parseEntry(token) {
  const [head, handler] = token.split(":");
  if (!handler) throw new TypeError(`invalid data-on entry: ${token}`);

  const [type, ...parts] = head.split(".");
  return { type, handler, modifiers: modifiersOf(parts) };
}

function modifiersOf(parts) {
  const modifiers = { prevent: false, stop: false, keys: [], debounce: undefined };
  for (let i = 0; i < parts.length; i++) {
    const part = parts[i];
    if (part === "prevent" || part === "stop") {
      modifiers[part] = true;
    } else if (part === "debounce") {
      // shortcut: a bare debounce waits 300 ms; a number after it is the wait in ms
      modifiers.debounce = DIGITS.test(parts[i + 1] ?? "") ? Number(parts[++i]) : DEFAULT_DEBOUNCE;
    } else {
      modifiers.keys.push(part);
    }
  }
  return modifiers;
}

// Without key modifiers every key passes; with them, the key must be one of the listed ones.
export function matchesKey({ keys }, key) {
  return keys.length === 0 || keys.some((name) => (KEY_NAMES[name] ?? name) === key);
}
