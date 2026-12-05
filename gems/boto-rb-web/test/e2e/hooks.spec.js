import { test, expect } from "@playwright/test";

test("a project hook runs on mount and on each update of the page", async ({ page }) => {
  await page.goto("/tally");
  await expect.poll(() => page.evaluate(() => window.tallyCalls?.mounted)).toBe(1);
  expect(await page.evaluate(() => window.tallyCalls)).toEqual({ mounted: 1, updated: 0 });

  await page.getByTestId("bump").click();
  await expect(page.getByTestId("tally-count")).toHaveText("Cliques: 1");
  await expect.poll(() => page.evaluate(() => window.tallyCalls.updated)).toBe(1);
});
