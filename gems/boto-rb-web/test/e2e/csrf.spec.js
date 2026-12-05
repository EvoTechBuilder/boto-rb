import { test, expect } from "@playwright/test";

test("an action without the csrf token is refused; the page, with its token, still works", async ({ page }) => {
  await page.goto("/tally");

  // A well-formed envelope for the page's own view, with no X-CSRF-Token: the session cookie came with the page.
  const view = await page.locator("boto-view").getAttribute("data-snapshot");
  const forged = await page.request.post("/_boto/web", {
    data: { v: 1, kind: "action", view, path: [], changed: {}, action: "bump", args: {} },
  });
  expect(forged.status()).toBe(403);

  await page.getByTestId("bump").click();
  await expect(page.getByTestId("tally-count")).toHaveText("Cliques: 1");
});
