import { test, expect } from "@playwright/test";

test("links between views swap the page without a reload, and the history follows them", async ({ page }) => {
  await page.goto("/");
  // A full reload would drop the marker; the navigation keeps the same window.
  await page.evaluate(() => {
    window.__marker = "kept";
  });

  await page.getByTestId("link-cart").click();
  await expect(page).toHaveURL(/\/cart$/);
  await expect(page.getByTestId("cart-page")).toBeVisible();
  expect(await page.evaluate(() => window.__marker)).toBe("kept");

  await page.goBack();
  await expect(page).toHaveURL(/\/$/);
  await expect(page.getByTestId("home")).toBeVisible();

  await page.goForward();
  await expect(page.getByTestId("cart-page")).toBeVisible();
  expect(await page.evaluate(() => window.__marker)).toBe("kept");
});
