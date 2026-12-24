import { test, expect } from "@playwright/test";

test("a literal prop on a component's tag reaches it, from the server and from the browser's render", async ({ page }) => {
  await page.goto("/kit-tags");
  await expect(page.getByTestId("literal").locator(".tk-tag")).toHaveAttribute("data-tone", "warning");
  await expect(page.getByTestId("literal").locator(".tk-tag")).toHaveAttribute("data-solid", "true");

  await page.getByTestId("show-extra").click();
  await expect(page.getByTestId("extra").locator(".tk-tag")).toHaveAttribute("data-tone", "warning");
});

test("a prop with no value has its default, also after the page redraws", async ({ page }) => {
  await page.goto("/kit-tags");
  await expect(page.getByTestId("default").locator(".tk-tag")).toHaveAttribute("data-tone", "neutral");

  await page.getByTestId("show-extra").click();
  await expect(page.getByTestId("extra-default").locator(".tk-tag")).toHaveAttribute("data-tone", "neutral");
  await expect(page.getByTestId("default").locator(".tk-tag")).toHaveAttribute("data-tone", "neutral");
});

test("a component inside another of the same tag keeps each content in its place", async ({ page }) => {
  await page.goto("/kit-tags");
  const outer = page.locator("main > tk-card");

  await expect(outer).toHaveCount(1);
  await expect(outer.locator("tk-card").getByTestId("inner")).toHaveText("Dentro: 0");
  await expect(outer.locator("tk-card").getByTestId("after-inner")).toHaveCount(0);
  await expect(outer.getByTestId("after-inner")).toHaveText("Depois: 0");
});

test("an open dialog stays open and modal when the page redraws", async ({ page }) => {
  await page.goto("/kit-tags");
  await page.getByTestId("open-native").click();
  await page.getByTestId("bump").click();

  await expect(page.getByTestId("native-count")).toHaveText("Total: 1");
  expect(await page.getByTestId("native").evaluate((el) => el.open && el.matches(":modal"))).toBe(true);
});

test("a tracked component keeps its own state with its item when the list changes", async ({ page }) => {
  await page.goto("/kit-tags");
  const cards = page.getByTestId("tracked").locator("boto-card");
  await cards.nth(1).getByTestId("card-bump").click();
  await expect(cards.nth(1).getByTestId("card-clicks")).toHaveText("Cliques: 1");

  await page.getByTestId("drop-first").click();

  await expect(cards).toHaveCount(1);
  await expect(cards.first().getByTestId("card-title")).toHaveText("Bia");
  await expect(cards.first().getByTestId("card-clicks")).toHaveText("Cliques: 1");
});
