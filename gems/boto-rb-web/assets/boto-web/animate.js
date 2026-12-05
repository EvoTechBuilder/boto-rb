// Enter and leave animations: data-enter and data-leave hold a list of classes (CSS or Tailwind).
// A leaving element stays in the DOM, marked data-leaving, until its animation ends.

const MAX_MS = 1000;

export const classesOf = (value) => (value ?? "").split(/\s+/).filter(Boolean);

// CSS times ("200ms", "0.2s", "0.2s, 300ms") in milliseconds; the longest one counts.
export function longestMs(...lists) {
  const times = lists.flatMap((list) =>
    (list ?? "").split(",").map((time) => (time.trim().endsWith("ms") ? parseFloat(time) : parseFloat(time) * 1000)),
  );
  return Math.max(0, ...times.map((ms) => (Number.isNaN(ms) ? 0 : ms)));
}

// Resolves when el ends its animation or transition, or after ms (capped at MAX_MS); at 0 it resolves at once.
function finished(el, ms) {
  return new Promise((resolve) => {
    if (ms <= 0) return resolve();
    const done = (ev) => {
      if (ev.target === el) finish();
    };
    const timer = setTimeout(finish, Math.min(ms, MAX_MS));
    function finish() {
      clearTimeout(timer);
      el.removeEventListener("animationend", done);
      el.removeEventListener("transitionend", done);
      resolve();
    }
    el.addEventListener("animationend", done);
    el.addEventListener("transitionend", done);
  });
}

const durationOf = (el) => {
  const style = globalThis.getComputedStyle(el);
  return longestMs(style.animationDuration, style.transitionDuration);
};

export function enter(el) {
  const classes = classesOf(el.dataset.enter);
  if (classes.length === 0) return;
  el.classList.add(...classes);
  finished(el, durationOf(el)).then(() => el.classList.remove(...classes));
}

// Marks el as leaving before returning, so a morph running right away already skips it.
export function leave(el) {
  el.setAttribute("data-leaving", "");
  el.classList.add(...classesOf(el.dataset.leave));
  return finished(el, durationOf(el)).then(() => el.remove());
}
