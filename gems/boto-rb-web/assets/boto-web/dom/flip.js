// FLIP for keyed lists: each element that moved starts at its old place and slides to the new one.
// The maps are keyed by element: data-key is only unique among siblings, so two lists can share a key.

export const prefersReducedMotion = () => globalThis.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false;

export function measure(elements) {
  return new Map([...elements].map((el) => {
    const { left, top } = el.getBoundingClientRect();
    return [el, { left, top }];
  }));
}

// Only the elements present in both maps and whose position changed get a move.
export function deltas(before, after) {
  const moves = new Map();
  for (const [el, rect] of after) {
    const old = before.get(el);
    if (!old) continue;
    const dx = old.left - rect.left;
    const dy = old.top - rect.top;
    if (dx !== 0 || dy !== 0) moves.set(el, { dx, dy });
  }
  return moves;
}

export function play(before, elements, { duration = 200, reduced = prefersReducedMotion() } = {}) {
  if (reduced) return;
  const moves = deltas(before, measure(elements));
  if (moves.size === 0) return;
  for (const [el, { dx, dy }] of moves) {
    el.style.transition = "none";
    el.style.transform = `translate(${dx}px, ${dy}px)`;
    void el.offsetWidth; // flush the start position so the next frame transitions from it
  }
  globalThis.requestAnimationFrame(() => {
    for (const el of moves.keys()) {
      el.style.transition = `transform ${duration}ms ease`;
      el.style.transform = "";
    }
  });
}
