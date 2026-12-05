
import { createRuntime } from "./runtime/runtime.js";
import { createNavigation } from "./dom/navigation.js";
import { HttpTransport } from "./net/transport.js";
import { appBase } from "./net/base.js";

const runtime = createRuntime({
  transport: globalThis.botoTransport ?? new HttpTransport({ base: appBase(import.meta.url) }),
});
createNavigation({ runtime }).listen();

if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", () => runtime.start(document));
} else {
  runtime.start(document);
}
