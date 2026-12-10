import { test, expect } from "@playwright/test";

test("the layout's theme survives a reload, and the HTML carries it before any JavaScript", async ({ page }) => {
  await page.goto("/tally");
  await expect(page.locator("html")).toHaveAttribute("data-theme", "light");

  await page.getByTestId("theme-toggle").click();
  await expect(page.getByTestId("theme-toggle")).toHaveText("dark");

  await page.reload();
  await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");

  // The page's own cookie jar: the HTML the server sends already has the theme, no runtime needed.
  const html = await (await page.request.get("/tally", { headers: { accept: "text/html" } })).text();
  expect(html).toContain('<html data-theme="dark">');
});

test("a layout component is mounted again after a navigation, with the new page's snapshot", async ({ page }) => {
  await page.goto("/");
  await page.getByTestId("theme-toggle").click();
  await expect(page.getByTestId("theme-toggle")).toHaveText("dark");

  await page.getByTestId("link-cart").click();
  await expect(page.getByTestId("cart-page")).toBeVisible();

  // The new layout's component shows the state from the cookie and still answers its clicks.
  await expect(page.getByTestId("theme-toggle")).toHaveText("dark");
  await page.getByTestId("theme-toggle").click();
  await expect(page.getByTestId("theme-toggle")).toHaveText("light");
});

test("a native form in the layout posts with its csrf token and is not refused", async ({ page }) => {
  await page.goto("/tally");
  await expect(page.locator('input[name="authenticity_token"]')).not.toHaveValue("");

  const [response] = await Promise.all([
    page.waitForResponse((response) => response.url().endsWith("/sign_out") && response.request().method() === "POST"),
    page.getByTestId("sign-out-button").click(),
  ]);

  expect(response.status()).toBe(200);
});
