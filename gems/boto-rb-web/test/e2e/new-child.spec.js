import { test, expect } from "@playwright/test";

test("a row the browser renders for a new child is mounted by the server: the child then answers its clicks", async ({ page }) => {
  await page.goto("/rows");
  const counters = page.locator("shop-counter");
  await expect(counters).toHaveCount(1);
  await expect(counters.first().getByTestId("counter-value")).toHaveText("1");

  await page.getByTestId("add-row").click();
  await expect(counters).toHaveCount(2);
  const added = counters.nth(1);
  // The new child's shell is empty until the mount envelope brings its HTML.
  await expect(added.getByTestId("counter-value")).toHaveText("2");

  await added.getByTestId("increment").click();
  await expect(added.getByTestId("counter-value")).toHaveText("3");
});
