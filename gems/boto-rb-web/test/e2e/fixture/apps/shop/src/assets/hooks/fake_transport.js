// A classic script (no exports), served as a file because :secure_headers forbids inline scripts. The :fake layout
// loads it before boot.js, which reads globalThis.botoTransport when it starts: the increment is answered here,
// so nothing leaves for /_boto/web.
(function () {
  let count = null;
  const payloadOf = (token) => {
    const base64 = token.split(".")[0].replace(/-/g, "+").replace(/_/g, "/");
    return JSON.parse(atob(base64));
  };
  globalThis.botoTransport = {
    async send(envelope) {
      if (envelope.action !== "increment") throw new Error("unknown action " + envelope.action);
      // A signed snapshot cannot be re-signed here, so the fake keeps the count after reading the first one.
      count ??= payloadOf(envelope.view).s.count;
      count += 1;
      return { v: 1, kind: "result", view: envelope.view, states: { count }, events: [], blocks: {} };
    },
    subscribe() {
      return () => {};
    },
    close() {},
  };
})();
