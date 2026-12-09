// Gzipped size of the browser runtime (assets/boto-web/*.js), kept under a 16 KB budget.

import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { pathToFileURL, fileURLToPath } from "node:url";
import { gzipSync } from "node:zlib";

export const LIMIT_BYTES = 16384;
export const RUNTIME_DIR = fileURLToPath(new URL("../assets/boto-web/", import.meta.url));

// Lines that are only a comment never reach the browser: the server drops them (Boto::Web::Assets), so they do not count.
export const servedSource = (source) => source.split("\n").filter((line) => !/^\s*\/\//.test(line)).join("\n");

// The runtime is measured as one bundle: all the .js files as served, concatenated, gzipped at level 9.
// The walk is recursive and sorted by the relative path, so the size does not depend on the directory order.
export function runtimeSize(dir = RUNTIME_DIR) {
  const source = readdirSync(dir, { recursive: true })
    .filter((name) => name.endsWith(".js"))
    .sort()
    .map((name) => servedSource(readFileSync(join(dir, name), "utf8")))
    .join("\n");
  const bytes = gzipSync(source, { level: 9 }).length;
  return { bytes, kb: Math.round((bytes / 1024) * 100) / 100, limit: LIMIT_BYTES, ok: bytes <= LIMIT_BYTES };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { bytes, kb, ok } = runtimeSize();
  console.log(`runtime gzip: ${bytes} bytes (${kb} KB), limit ${LIMIT_BYTES} bytes`);
  if (!ok) {
    console.error("runtime above the 16 KB limit");
    process.exit(1);
  }
}
