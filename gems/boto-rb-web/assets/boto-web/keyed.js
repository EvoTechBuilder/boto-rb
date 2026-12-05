// Matches the keyed children of one parent: the plan says which old entry stays (and where), which leaves and which enters.
// Keys are compared in order: a key repeated in the new list is added again, a key repeated in the old list is removed.

export function diffKeys(oldKeys, newKeys) {
  const free = new Map();
  oldKeys.forEach((key, oldIndex) => free.set(key, [...(free.get(key) ?? []), oldIndex]));

  const order = newKeys.map((key, newIndex) => ({ newIndex, oldIndex: free.get(key)?.shift() ?? null }));
  const kept = new Set(order.map((entry) => entry.oldIndex).filter((index) => index !== null));

  return {
    order,
    removed: oldKeys.flatMap((_, oldIndex) => (kept.has(oldIndex) ? [] : [oldIndex])),
    added: order.filter((entry) => entry.oldIndex === null).map((entry) => entry.newIndex),
  };
}
