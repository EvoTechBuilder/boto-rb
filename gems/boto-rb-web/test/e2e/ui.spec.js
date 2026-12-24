import { test, expect } from "@playwright/test";

// The official kit, boto-rb-ui: its dialog and its classes in a real page.

const dialog = (page) => page.getByRole("dialog", { name: "Excluir o prato?" });
const isModal = (page) => dialog(page).evaluate((el) => el.matches(":modal"));

test("the dialog opens as a modal, closes with Esc, gives the focus back and opens again", async ({ page }) => {
  await page.goto("/ui");
  await expect(dialog(page)).toHaveCount(0);

  await page.getByTestId("open").click();
  await expect(dialog(page)).toBeVisible();
  expect(await isModal(page)).toBe(true);

  await page.keyboard.press("Escape");
  await expect(dialog(page)).toHaveCount(0);
  await expect(page.getByTestId("state")).toHaveText("fechado");
  await expect(page.getByTestId("open")).toBeFocused();

  await page.getByTestId("open").click();
  await expect(dialog(page)).toBeVisible();
});

test("the dialog stays open when the page redraws, and an action closes it", async ({ page }) => {
  await page.goto("/ui");
  await page.getByTestId("open").click();
  await page.getByTestId("bump").click();

  await expect(page.getByTestId("count")).toHaveText("Total: 1");
  expect(await isModal(page)).toBe(true);

  await page.getByTestId("destroy").click();
  await expect(dialog(page)).toHaveCount(0);
  await expect(page.getByTestId("state")).toHaveText("fechado");
});

test("a field the endpoint refuses gets the border of the error", async ({ page }) => {
  await page.goto("/ui");
  const name = page.locator("#dish_name");
  const border = () => name.evaluate((el) => getComputedStyle(el).borderTopColor);
  const before = await border();

  await name.fill("taken");
  await page.locator("#dish_quantity").fill("1");
  await page.locator("#dish_price").fill("10.50");
  await page.locator("#dish_category").selectOption("main");
  await page.getByRole("button", { name: "Salvar" }).click();

  await expect(name).toHaveAttribute("aria-invalid", "true");
  await name.blur();
  expect(await border()).not.toBe(before);
});

test("the project's CSS wins over the kit's, and a hidden element stays hidden", async ({ page }) => {
  await page.goto("/ui");

  await expect(page.getByTestId("wide")).toHaveCSS("padding-left", "40px");
  await expect(page.getByTestId("hidden")).toBeHidden();
});
