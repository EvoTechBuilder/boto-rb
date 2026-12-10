// The page's live stream. A message names the paths it refreshes ([] is the view); a message without paths refreshes
// the view. A burst of messages for one path refreshes it once, delay ms after the last one.
// open(request) moves to a new request (a re-signed snapshot): the previous stream stays until the new one is open and
// the refreshes already waiting are kept, so a message published while the stream changes is not lost.
export function createLive(transport, refreshAt, { delay = 100 } = {}) {
  const timers = new Map();
  let current = null;

  function schedule({ paths = [[]] }) {
    for (const path of paths) {
      const key = JSON.stringify(path);
      clearTimeout(timers.get(key));
      timers.set(key, setTimeout(() => refreshAt(path), delay));
    }
  }

  return {
    open(request) {
      const previous = current;
      current = request ? transport.subscribe(request.view, schedule, request.components ?? []) : null;
      if (previous) (current?.opened ?? Promise.resolve()).then(() => previous());
    },
    stop() {
      for (const timer of timers.values()) clearTimeout(timer);
      timers.clear();
      current?.();
      current = null;
    },
  };
}

// One stream for one request: stop() ends it.
export function liveRefresh(transport, request, refreshAt, options) {
  const live = createLive(transport, refreshAt, options);
  live.open(request);
  return () => live.stop();
}
