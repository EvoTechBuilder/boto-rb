// Test hook: it counts its calls on the window, because the morph resets the attributes a hook sets on its element.
export function mounted() {
  window.tallyCalls = { mounted: (window.tallyCalls?.mounted ?? 0) + 1, updated: window.tallyCalls?.updated ?? 0 };
}

export function updated() {
  window.tallyCalls = { ...window.tallyCalls, updated: window.tallyCalls.updated + 1 };
}
