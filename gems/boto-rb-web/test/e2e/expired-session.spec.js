import { test, expect } from "@playwright/test";

// The session lost its CSRF token (cleared here): the action's 403 says so, the page reloads once and works again.
// The page must be older than 10 s for the reload, so the clock moves on instead of the test waiting.
test("an action with a session without a CSRF token reloads the page, and the next click works", async ({ page }) => {
  await page.clock.install();
  await page.goto("/tally");
  await page.clock.fastForward(11_000);
  await page.context().clearCookies();

  const reloaded = page.waitForEvent("load");
  await page.getByTestId("bump").click();
  await reloaded;

  await page.getByTestId("bump").click();
  await expect(page.getByTestId("tally-count")).toHaveText("Cliques: 1");
});

// A page that loses its token right after loading (cookies blocked) is not reloaded again: no loop.
test("a page loaded under 10 s ago does not reload on the same refusal", async ({ page }) => {
  await page.goto("/tally");
  await page.context().clearCookies();

  const refused = page.waitForResponse((response) => response.status() === 403);
  await page.getByTestId("bump").click();
  await refused;

  await expect(page.getByTestId("tally-count")).toHaveText("Cliques: 0");
  expect(await page.evaluate(() => performance.getEntriesByType("navigation")[0].type)).toBe("navigate");
});
