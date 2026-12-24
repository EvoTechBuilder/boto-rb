// Opens the page's native dialog, as a library would: showModal writes the open attribute the template does not have.
export function mounted(el) {
  el.addEventListener("click", () => document.getElementById("native").showModal());
}
