// The <dialog> is the span's previous sibling. The morph freezes what is inside an element with a hook, so
// the hook lives on the span, and a close() does not bubble, so the span relays it as "dismiss".
export function mounted(element) {
  const dialog = element.previousElementSibling;
  dialog.addEventListener("close", () => element.dispatchEvent(new CustomEvent("dismiss", { bubbles: true })));
  sync(element);
}

export function updated(element) {
  sync(element);
}

function sync(element) {
  const dialog = element.previousElementSibling;
  const wanted = element.dataset.open === "true";
  if (wanted && !dialog.open) dialog.showModal();
  else if (!wanted && dialog.open) dialog.close();
}
