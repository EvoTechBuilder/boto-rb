// Signals without DOM. Reading `.value` inside an effect or computed records the
// dependency; `tracking` holds the node running now.

let tracking = null;
let batchDepth = 0;
let flushing = false;
const queue = new Set();

function subscribe(subs) {
  if (!tracking) return;
  subs.add(tracking);
  tracking.sources.add(subs);
}

function unlink(node) {
  for (const subs of node.sources) subs.delete(node);
  node.sources.clear();
}

function notify(subs) {
  for (const node of [...subs]) node.invalidate();
}

function runTracked(node, fn) {
  const previous = tracking;
  tracking = node;
  try {
    return fn();
  } finally {
    tracking = previous;
  }
}

function schedule(node) {
  queue.add(node);
  if (batchDepth === 0) flush();
}

// A flush in progress picks up the effects scheduled while it runs.
function flush() {
  if (flushing) return;
  flushing = true;
  try {
    while (queue.size) {
      const [node] = queue;
      queue.delete(node);
      node.run();
    }
  } finally {
    flushing = false;
  }
}

export function batch(fn) {
  batchDepth++;
  try {
    return fn();
  } finally {
    batchDepth--;
    if (batchDepth === 0) flush();
  }
}

export function signal(initial) {
  let value = initial;
  const subs = new Set();
  return {
    get value() {
      subscribe(subs);
      return value;
    },
    set value(next) {
      if (Object.is(next, value)) return;
      value = next;
      // Batched: no effect runs mid-propagation, only at the end.
      batch(() => notify(subs));
    },
  };
}

// Lazy: marked dirty when a dependency changes, recomputed on the next read.
export function computed(fn) {
  const subs = new Set();
  let value;
  let dirty = true;
  const node = {
    sources: new Set(),
    invalidate() {
      if (dirty) return;
      dirty = true;
      notify(subs);
    },
  };
  return {
    get value() {
      subscribe(subs);
      if (dirty) {
        unlink(node);
        value = runTracked(node, fn);
        dirty = false;
      }
      return value;
    },
  };
}

export function effect(fn) {
  const node = {
    sources: new Set(),
    disposed: false,
    invalidate() {
      schedule(this);
    },
    run() {
      if (this.disposed) return;
      unlink(this);
      runTracked(this, fn);
    },
  };
  node.run();
  return () => {
    node.disposed = true;
    unlink(node);
    queue.delete(node);
  };
}
