// Each channel event asks for a refresh; a burst becomes one (trailing debounce).

export function liveRefresh(transport, viewSnapshot, onRefresh, { delay = 100 } = {}) {
  let timer = null;
  const unsubscribe = transport.subscribe(viewSnapshot, () => {
    clearTimeout(timer);
    timer = setTimeout(onRefresh, delay);
  });
  return () => {
    clearTimeout(timer);
    unsubscribe();
  };
}
