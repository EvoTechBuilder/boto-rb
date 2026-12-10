import { test, expect } from "@playwright/test";
import { mkdirSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { LIMIT_BYTES, runtimeSize } from "../../scripts/size.js";
import { gotoLive } from "./support.js";

// The numbers are printed and kept in test-results/, not asserted: only the size has a limit, and the fps needs a frame.
const OUT = fileURLToPath(new URL("../../test-results/metrics.json", import.meta.url));
const results = {};

const round = (value) => Math.round(value * 100) / 100;

function percentile(sorted, p) {
  return sorted[Math.min(sorted.length - 1, Math.ceil(p * sorted.length) - 1)];
}

test.afterAll(() => {
  mkdirSync(dirname(OUT), { recursive: true });
  writeFileSync(OUT, `${JSON.stringify(results, null, 2)}\n`);
  console.log(`metrics: ${JSON.stringify(results, null, 2)}`);
});

test("latency: median and p95 of 50 cart actions, from the click to the DOM update", async ({ page }) => {
  await page.goto("/cart");
  // The page clock marks the moment of the click and the first DOM mutation after it.
  await page.evaluate(() => {
    window.__t1 = null;
    new MutationObserver(() => {
      if (window.__t0 !== undefined && window.__t1 === null) window.__t1 = performance.now();
    }).observe(document.body, { subtree: true, childList: true, attributes: true, characterData: true });
  });

  const durations = [];
  for (let i = 0; i < 50; i++) {
    // Add and remove alternate, so every action changes the cart.
    const target = i % 2 === 0 ? page.getByTestId("add-1") : page.getByTestId("remove-item").first();
    await page.evaluate(() => {
      window.__t0 = performance.now();
      window.__t1 = null;
    });
    await target.click();
    await page.waitForFunction(() => window.__t1 !== null);
    durations.push(await page.evaluate(() => window.__t1 - window.__t0));
  }

  const sorted = [...durations].sort((a, b) => a - b);
  results.latency = {
    actions: durations.length,
    median_ms: round(percentile(sorted, 0.5)),
    p95_ms: round(percentile(sorted, 0.95)),
  };
  expect(durations).toHaveLength(50);
});

test("size: the gzipped runtime stays within 16 KB", () => {
  results.size = runtimeSize();
  expect(results.size.bytes).toBeLessThanOrEqual(LIMIT_BYTES);
});

test("fps: a 200-item list reordered with FLIP, frames counted for one second after the reorder", async ({ page }) => {
  await gotoLive(page, "/orders");
  const orders = page.getByTestId("order");
  const before = await orders.count();
  await page.getByTestId("seed").click();
  await expect(orders).toHaveCount(before + 200);

  // The frame loop starts at the first mutation of the list, which is the reorder's morph.
  await page.evaluate(() => {
    window.__done = false;
    const observer = new MutationObserver(() => {
      observer.disconnect();
      const frames = (window.__frames = []);
      const start = performance.now();
      const tick = (time) => {
        frames.push(time);
        if (time - start < 1000) requestAnimationFrame(tick);
        else window.__done = true;
      };
      requestAnimationFrame(tick);
    });
    observer.observe(document.querySelector("[data-test=orders]"), { subtree: true, childList: true, attributes: true });
  });
  await page.getByTestId("reverse-order").click();
  await page.waitForFunction(() => window.__done === true, null, { timeout: 10000 });

  const frames = await page.evaluate(() => window.__frames);
  const intervals = frames.slice(1).map((time, i) => time - frames[i]);
  results.fps = {
    items: before + 200,
    frames: frames.length,
    avg_fps: round(((frames.length - 1) * 1000) / (frames.at(-1) - frames[0])),
    worst_interval_ms: round(Math.max(...intervals)),
  };
  expect(frames.length).toBeGreaterThan(1);
});
