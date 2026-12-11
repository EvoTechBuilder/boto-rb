// Test hook for the kit: it only marks the element on mount, so a test can see the hook ran.
export function mounted(element) {
  element.dataset.autosized = "true";
}
