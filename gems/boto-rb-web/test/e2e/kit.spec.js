import { test, expect } from "@playwright/test";

// The fixture uses the test-only UI kit boto-ui-testkit (prefix tk): its card, input, hook and CSS.

test("the kit's card renders its title and content, and an action in the content changes the view", async ({ page }) => {
  await page.goto("/testkit");

  await expect(page.locator("tk-card h2")).toHaveText("Contador");
  await page.getByTestId("kit-bump").click();

  await expect(page.getByTestId("kit-count")).toHaveText("Cliques: 1");
});

test("the kit's input binds to the page's state with [(model)]", async ({ page }) => {
  await page.goto("/testkit");

  await page.locator("tk-input input").fill("Ana");

  await expect(page.getByTestId("kit-name")).toHaveText("Nome: Ana");
});

test("the kit's hook runs on the element that asks for it", async ({ page }) => {
  await page.goto("/testkit");

  await expect(page.getByTestId("kit-hook")).toHaveAttribute("data-autosized", "true");
});

test("the kit's CSS is in the project's stylesheet: the card has its border", async ({ page }) => {
  await page.goto("/testkit");

  const border = await page.locator(".tk-card").evaluate((element) => {
    const style = getComputedStyle(element);
    return { width: style.borderTopWidth, style: style.borderTopStyle };
  });
  expect(border).toEqual({ width: "1px", style: "solid" });
});

test("a form field drawn with as: the kit's input writes to the form's state", async ({ page }) => {
  await page.goto("/testkit/form");

  await page.locator("form tk-input input").fill("Risoto");

  await expect(page.getByTestId("kit-form-name")).toHaveText("Risoto");
});
