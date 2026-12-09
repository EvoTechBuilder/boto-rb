// The browser's location, which Node does not have: the runtime reads it when it builds an envelope (dom/browser.js).
// The address is a fixed page, so the envelopes of a test are the same on every run.
globalThis.location ??= new URL("https://app.test/cart?coupon=BLACK10");
