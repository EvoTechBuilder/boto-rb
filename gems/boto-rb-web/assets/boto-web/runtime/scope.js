
import { signal, computed, batch } from "./signals.js";
import { hydrate, dehydrate } from "../template/hydrate.js";
import { D } from "../template/decimal.js";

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

const sameJson = (type, value, json) => JSON.stringify(dehydrate(type, value)) === JSON.stringify(json);

function modelValue(type, raw) {
  if (raw === null || type === "boolean") return raw;
  if (raw === "") return null;
  const read = READERS[type];
  return read ? read(raw) : raw;
}

export function createScope({ module, payload }) {
  const types = module.types ?? {};
  const states = new Map();
  const inputs = new Map();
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

  for (const [name, json] of Object.entries(payload.i ?? {})) {
    const cell = signal(hydrate(types[name], json));
    inputs.set(name, cell);
    Object.defineProperty($, name, { enumerable: true, get: () => cell.value });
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
          if (cell && !sameJson(types[name], cell.value, json)) cell.value = hydrate(types[name], json);
        }
      });
    },
    // A state among the values is the child's model the parent writes: it goes through $, so it is sent back.
    setInputs(values) {
      let changed = false;
      batch(() => {
        for (const [name, json] of Object.entries(values)) {
          const cell = inputs.get(name) ?? states.get(name);
          if (cell && !sameJson(types[name], cell.value, json)) {
            if (inputs.has(name)) cell.value = hydrate(types[name], json);
            else $[name] = hydrate(types[name], json);
            changed = true;
          }
        }
      });
      return changed;
    },
    dehydrated,
    inputs() {
      return Object.fromEntries([...inputs].map(([name, cell]) => [name, dehydrate(types[name], cell.value)]));
    },
    // Equal values are skipped, so a child and its parent bound to each other cannot keep writing one another.
    setModel(name, raw) {
      const value = modelValue(types[name], raw);
      if (value !== undefined && !sameJson(types[name], $[name], dehydrate(types[name], value))) $[name] = value;
    },
    setPending(name, on) {
      pendingOf(name).value = on;
    },
  };
}
