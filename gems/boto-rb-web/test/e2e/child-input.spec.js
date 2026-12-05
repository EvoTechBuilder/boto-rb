import { test, expect } from "@playwright/test";

test("the page's state is an input of a child component: the child re-renders when the page changes it", async ({ page }) => {
  await page.goto("/badges");
  const badge = page.locator("shop-badge .badge");
  await expect(badge).toHaveText("Novo");

  await page.getByTestId("rename").click();
  await expect(badge).toHaveText("Velho");
});
