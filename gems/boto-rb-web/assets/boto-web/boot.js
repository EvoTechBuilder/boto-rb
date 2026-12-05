
import { createRuntime } from "./runtime.js";
import { createNavigation } from "./navigation.js";
import { HttpTransport } from "./transport.js";

const runtime = createRuntime({ transport: globalThis.botoTransport ?? new HttpTransport() });
createNavigation({ runtime }).listen();

if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", () => runtime.start(document));
} else {
  runtime.start(document);
}
