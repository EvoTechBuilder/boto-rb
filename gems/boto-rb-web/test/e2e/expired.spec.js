import { test, expect } from "@playwright/test";

// The login has expired: the action's 401 carries X-Boto-Login, so the page goes to the login with itself as return_to.
test("an action with an expired login goes to the login and back to the page", async ({ page }) => {
  await page.goto("/expired");

  await page.getByTestId("bump").click();

  await expect(page).toHaveURL(/\/login\?return_to=%2Fexpired$/);
});
