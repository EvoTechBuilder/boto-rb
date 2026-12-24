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

// Pairs [oldIndex, newIndex] of equal names, in order and as many as possible (a longest common subsequence),
// so a sibling that enters, leaves or changes its tag does not recreate the ones after it.
export function alignNames(oldNames, newNames) {
  const pairs = [];
  let start = 0;
  while (start < oldNames.length && start < newNames.length && oldNames[start] === newNames[start]) pairs.push([start, start++]);

  // sizes[i][j]: how many pairs the names from i and from j still give.
  const olds = oldNames.slice(start);
  const news = newNames.slice(start);
  const sizes = Array.from({ length: olds.length + 1 }, () => new Uint32Array(news.length + 1));
  for (let i = olds.length - 1; i >= 0; i--) {
    for (let j = news.length - 1; j >= 0; j--) {
      sizes[i][j] = olds[i] === news[j] ? sizes[i + 1][j + 1] + 1 : Math.max(sizes[i + 1][j], sizes[i][j + 1]);
    }
  }

  for (let i = 0, j = 0; i < olds.length && j < news.length; ) {
    if (olds[i] === news[j]) pairs.push([start + i++, start + j++]);
    else if (sizes[i + 1][j] >= sizes[i][j + 1]) i++;
    else j++;
  }
  return pairs;
}
