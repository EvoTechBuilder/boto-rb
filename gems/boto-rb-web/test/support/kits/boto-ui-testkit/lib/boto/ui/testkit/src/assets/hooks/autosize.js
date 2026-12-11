// Test hook for the kit: it only marks the element, so a test can see the hook ran.
export default function autosize(element) {
  element.dataset.autosized = "true";
}
