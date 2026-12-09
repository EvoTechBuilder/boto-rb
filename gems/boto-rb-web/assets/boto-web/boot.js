
import { createRuntime } from "./runtime/runtime.js";
import { createNavigation } from "./dom/navigation.js";
import { HttpTransport } from "./net/transport.js";
import { appBase } from "./net/base.js";
import { createCommands } from "./dom/browser.js";

// The commands of an answer go through the navigation, which needs the runtime: both are built before any answer.
const runtime = createRuntime({
  transport: globalThis.botoTransport ?? new HttpTransport({ base: appBase(import.meta.url) }),
  runCommands: (list) => commands(list),
});
const navigation = createNavigation({ runtime });
const commands = createCommands({ navigate: navigation.navigate });
navigation.listen();

if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", () => runtime.start(document));
} else {
  runtime.start(document);
}
