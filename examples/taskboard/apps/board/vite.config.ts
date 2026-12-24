import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";

// boto run sets these: the page's base path behind the gateway, the HMR port the browser connects to, and the APIs
// to proxy (prefix -> origin). Without them the app runs on its own port with no proxy.
const proxyTargets: Record<string, string> = JSON.parse(process.env.BOTO_PROXY ?? "{}");
const hmrPort = process.env.BOTO_HMR_PORT;

const proxy = Object.fromEntries(
  Object.entries(proxyTargets).map(([prefix, target]) => [
    prefix,
    {
      target,
      changeOrigin: true,
      // WebSockets too: the API compares Origin with Host, so the proxy rewrites both.
      ws: true,
      rewriteWsOrigin: true,
      rewrite: (path: string) => path.slice(prefix.length),
    },
  ]),
);

export default defineConfig({
  base: process.env.BOTO_BASE_PATH ?? "/",
  plugins: [react()],
  server: {
    proxy,
    ...(hmrPort ? { hmr: { clientPort: Number(hmrPort) } } : {}),
  },
});
