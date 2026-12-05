// The mount prefix of the app ("" at the root, "/<project>" under the gateway), read from the URL of a boto-web module.

export function appBase(moduleUrl) {
  return new URL("../", moduleUrl).pathname.replace(/\/$/, "");
}
