
// One live stream per page. A message names the paths it refreshes ([] is the view); a message without paths
// refreshes the view. A burst of messages for one path refreshes it once, delay ms after the last one.
export function liveRefresh(transport, { view, components = [] }, refreshAt, { delay = 100 } = {}) {
  const timers = new Map();
  const unsubscribe = transport.subscribe(
    view,
    ({ paths = [[]] }) => {
      for (const path of paths) {
        const key = JSON.stringify(path);
        clearTimeout(timers.get(key));
        timers.set(key, setTimeout(() => refreshAt(path), delay));
      }
    },
    components,
  );
  return () => {
    for (const timer of timers.values()) clearTimeout(timer);
    unsubscribe();
  };
}
