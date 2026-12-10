// Copies the theme of the theme component to <html>, where the dark variant of application.css reads it.
export function mounted(el) {
  apply(el);
}

export function updated(el) {
  apply(el);
}

function apply(el) {
  document.documentElement.dataset.theme = el.dataset.theme;
}
