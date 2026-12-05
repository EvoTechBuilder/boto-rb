import { test, expect } from "@playwright/test";

test("a page writes a cookie on an action: the choice survives a reload and the cookie is HttpOnly and Lax", async ({ page, context }) => {
  await page.goto("/preferences");
  await expect(page.getByTestId("currency")).toHaveText("BRL");

  await page.getByTestId("choose-usd").click();
  await expect(page.getByTestId("currency")).toHaveText("USD");

  await page.reload();
  await expect(page.getByTestId("currency")).toHaveText("USD");

  const cookie = (await context.cookies()).find((c) => c.name === "currency");
  expect(cookie).toMatchObject({ httpOnly: true, sameSite: "Lax" });
});
