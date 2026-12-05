// A component's state in the browser: a signal per state; inputs and computeds are read-only.

import { signal, computed, batch } from "./signals.js";
import { hydrate, dehydrate } from "./hydrate.js";
import { D } from "./decimal.js";

// Text the type cannot read (say "1,5" as a decimal) gives undefined, and the assignment is skipped.
const READERS = {
  integer: (raw) => (/^-?\d+$/.test(raw) ? Number(raw) : undefined),
  decimal: (raw) => {
    try {
      return D.from(raw);
    } catch {
      return undefined;
    }
  },
};

// A [(model)] field arrives as text (or checked for a boolean) and takes the type of its state.
function modelValue(type, raw) {
  if (type === "boolean") return raw;
  if (raw === "") return null;
  const read = READERS[type];
  return read ? read(raw) : raw;
}

export function createScope({ module, payload }) {
  const types = module.types ?? {};
  const states = new Map();
  const changed = new Set();
  const pending = new Map();
  const $ = {};

  const pendingOf = (name) => {
    if (!pending.has(name)) pending.set(name, signal(false));
    return pending.get(name);
  };

  for (const [name, json] of Object.entries(payload.s ?? {})) {
    const cell = signal(hydrate(types[name], json));
    states.set(name, cell);
    Object.defineProperty($, name, {
      enumerable: true,
      get: () => cell.value,
      set: (value) => {
        cell.value = value;
        changed.add(name);
      },
    });
  }

  // Getter only: assigning to an input throws in strict mode.
  for (const [name, json] of Object.entries(payload.i ?? {})) {
    const value = hydrate(types[name], json);
    Object.defineProperty($, name, { enumerable: true, get: () => value });
  }

  for (const [name, fn] of Object.entries(module.computeds ?? {})) {
    const cell = computed(() => fn($));
    Object.defineProperty($, name, { enumerable: true, get: () => cell.value });
  }

  $.$pending = (name) => pendingOf(name).value;

  const dehydrated = (name) => dehydrate(types[name], states.get(name).value);

  return {
    $,
    changed() {
      return Object.fromEntries([...changed].map((name) => [name, dehydrated(name)]));
    },
    // After an answer: a name leaves changed only if it still holds the value that was sent; typing during the action stays.
    settle(sent) {
      for (const [name, value] of Object.entries(sent)) {
        if (changed.has(name) && JSON.stringify(dehydrated(name)) === JSON.stringify(value)) changed.delete(name);
      }
    },
    // The server's states: a value equal to the current one is skipped, so a block refresh cannot loop.
    apply(values) {
      batch(() => {
        for (const [name, json] of Object.entries(values)) {
          const cell = states.get(name);
          if (!cell) continue;
          if (JSON.stringify(dehydrate(types[name], cell.value)) === JSON.stringify(json)) continue;
          cell.value = hydrate(types[name], json);
        }
      });
    },
    setModel(name, raw) {
      const value = modelValue(types[name], raw);
      if (value !== undefined) $[name] = value;
    },
    setPending(name, on) {
      pendingOf(name).value = on;
    },
  };
}
