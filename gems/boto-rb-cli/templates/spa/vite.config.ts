import react from "@vitejs/plugin-react";
import type { ProxyOptions } from "vite";
import { defineConfig } from "vite";

// boto run sets these: the page's base path behind the gateway, the HMR port the browser connects to, and the APIs
// to proxy (prefix -> origin). Without them the app runs on its own port with no proxy.
const proxyTargets: Record<string, string> = JSON.parse(process.env.BOTO_PROXY ?? "{}");
const hmrPort = process.env.BOTO_HMR_PORT;

const PATH_ATTRIBUTE = /^\s*path=/i;

// The proxy strips the prefix, so a cookie path the API writes (/auth) does not match the path the browser calls (/tickets/auth).
export function prefixCookiePath(cookie: string, prefix: string): string {
  const [pair, ...attributes] = cookie.split(";");
  if (!attributes.some((attribute) => PATH_ATTRIBUTE.test(attribute))) {
    return `${cookie}; path=${prefix}/`;
  }
  const prefixed = attributes.map((attribute) => attribute.replace(PATH_ATTRIBUTE, (match) => match + prefix));
  return [pair, ...prefixed].join(";");
}

function proxyFor(prefix: string, target: string): ProxyOptions {
  return {
    target,
    changeOrigin: true,
    // WebSockets too: the API compares Origin with Host, so the proxy rewrites both.
    ws: true,
    rewriteWsOrigin: true,
    rewrite: (path: string) => path.slice(prefix.length),
    configure: (proxy) =>
      proxy.on("proxyRes", (res) => {
        const cookies = res.headers["set-cookie"];
        if (cookies) res.headers["set-cookie"] = cookies.map((cookie) => prefixCookiePath(cookie, prefix));
      }),
  };
}

const proxy = Object.fromEntries(
  Object.entries(proxyTargets).map(([prefix, target]) => [prefix, proxyFor(prefix, target)]),
);

export default defineConfig({
  base: process.env.BOTO_BASE_PATH ?? "/",
  plugins: [react()],
  server: {
    proxy,
    ...(hmrPort ? { hmr: { clientPort: Number(hmrPort) } } : {}),
  },
});
