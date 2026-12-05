// Entry point: the page loads it as a module and it starts the runtime once the DOM is ready.

import { createRuntime } from "./runtime.js";
import { HttpTransport } from "./transport.js";

const runtime = createRuntime({ transport: globalThis.botoTransport ?? new HttpTransport() });

if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", () => runtime.start(document));
} else {
  runtime.start(document);
}
