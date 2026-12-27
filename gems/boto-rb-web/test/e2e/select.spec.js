import { test, expect } from "@playwright/test";

// The ui-select of the official kit. It draws its own list so that it is the same everywhere: these run in every browser.

const box = (page, name) => page.getByRole("combobox", { name });
const list = (page, name) => page.getByRole("listbox", { name });
const option = (page, name) => page.getByRole("option", { name, exact: true });
const active = (page) => page.locator(".ui-select-item[data-active]");

async function open(page) {
  await page.goto("/ui");
  await expect(page.locator(".ui-select-button")).toHaveCount(4);
}

async function fillDish(page) {
  await page.locator("#dish_name").fill("Pato");
  await page.locator("#dish_quantity").fill("1");
  await page.locator("#dish_price").fill("10.50");
}

const fits = (page, name) =>
  list(page, name).evaluate((el) => {
    const { top, bottom, left, right } = el.getBoundingClientRect();
    return top >= 0 && left >= 0 && bottom <= innerHeight && right <= innerWidth;
  });

test("the mouse opens the list, picks an option and closes it", async ({ page }) => {
  await open(page);
  await box(page, "Fruta").click();
  await expect(list(page, "Fruta")).toBeVisible();
  await expect(box(page, "Fruta")).toHaveAttribute("aria-expanded", "true");
  await expect(option(page, "Nenhuma")).toHaveAttribute("aria-selected", "true");

  await option(page, "Mamão").click();
  await expect(list(page, "Fruta")).toHaveCount(0);
  await expect(box(page, "Fruta")).toHaveText("Mamão");
  await expect(page.getByTestId("fruit")).toHaveText("papaya");

  await box(page, "Fruta").click();
  await box(page, "Fruta").click();
  await expect(list(page, "Fruta")).toHaveCount(0);
});

test("the keyboard opens, moves past a disabled option, picks and cancels", async ({ page }) => {
  await open(page);
  await box(page, "Fruta").focus();
  await page.keyboard.press("ArrowDown");
  await expect(active(page)).toHaveText("Nenhuma");
  await page.keyboard.press("ArrowDown");
  await page.keyboard.press("ArrowDown");
  await expect(active(page)).toHaveText("Mamão");
  await expect(box(page, "Fruta")).toHaveAttribute("aria-activedescendant", await active(page).getAttribute("id"));

  await page.keyboard.press("Enter");
  await expect(page.getByTestId("fruit")).toHaveText("papaya");
  await expect(box(page, "Fruta")).toBeFocused();

  await page.keyboard.press("Home");
  await page.keyboard.press("Escape");
  await expect(list(page, "Fruta")).toHaveCount(0);
  await expect(page.getByTestId("fruit")).toHaveText("papaya");
});

test("letters go to the option that starts with them, and the same letter to the next one", async ({ page }) => {
  await open(page);
  await box(page, "Fruta").focus();
  await page.keyboard.type("m");
  await expect(active(page)).toHaveText("Maçã");
  await page.keyboard.type("m");
  await expect(active(page)).toHaveText("Mamão");
  await page.keyboard.press("Tab");
  await expect(page.getByTestId("fruit")).toHaveText("papaya");
});

test("a disabled option takes no click, and the groups have names", async ({ page }) => {
  await open(page);
  await box(page, "Fruta").click();
  await expect(page.getByRole("group", { name: "Doces" }).getByRole("option")).toHaveCount(2);

  await option(page, "Uva").click({ force: true });
  await expect(list(page, "Fruta")).toBeVisible();
  await expect(page.getByTestId("fruit")).toHaveText("");
});

test("the list stays open, on the same option, when the page redraws", async ({ page }) => {
  await open(page);
  await box(page, "Fruta").focus();
  await page.keyboard.press("ArrowDown");
  await page.keyboard.press("End");
  await page.getByTestId("bump").dispatchEvent("click");

  await expect(page.getByTestId("count")).toHaveText("Total: 1");
  await expect(list(page, "Fruta")).toBeVisible();
  await expect(active(page)).toHaveText("Limão");
});

test("the form helper draws its groups, its label focuses the button and the endpoint's error marks it", async ({ page }) => {
  await open(page);
  await page.getByText("Categoria", { exact: true }).click();
  await expect(box(page, "Categoria")).toBeFocused();

  await fillDish(page);
  await box(page, "Categoria").click();
  await page.getByRole("group", { name: "Salgados" }).getByRole("option", { name: "Esgotado" }).click();
  await page.getByRole("button", { name: "Salvar" }).click();

  await expect(page.locator("#dish_category-error")).toHaveText("is sold out");
  await expect(box(page, "Categoria")).toHaveAttribute("aria-invalid", "true");
  await expect(box(page, "Categoria")).toBeFocused();
  await expect(box(page, "Categoria")).toHaveAccessibleDescription("is sold out");
});

test("a required select with no choice holds the form", async ({ page, browserName }) => {
  await open(page);
  let sent = false;
  page.on("request", (request) => (sent ||= request.method() === "POST"));

  await fillDish(page);
  await page.getByRole("button", { name: "Salvar" }).click();
  if (browserName !== "webkit") await expect(box(page, "Categoria")).toBeFocused();
  expect(await page.locator("#dish_category").evaluate((el) => el.validity.valueMissing)).toBe(true);
  expect(sent).toBe(false);
});

test("a long list opens on the choice, scrolls, and follows the options of the state", async ({ page }) => {
  await open(page);
  await box(page, "Mesa").click();
  await expect(option(page, "Mesa 40")).toBeInViewport();
  await page.keyboard.press("End");
  await expect(option(page, "Mesa 60")).toBeInViewport();
  await page.keyboard.press("Escape");

  await page.getByTestId("add-table").click();
  await box(page, "Mesa").click();
  await expect(option(page, "Balcão")).toHaveCount(1);
  await expect(option(page, "Mesa 40")).toHaveAttribute("aria-selected", "true");
});

test("the list fits in a small window", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 300 });
  await open(page);
  await box(page, "Mesa").scrollIntoViewIfNeeded();
  await box(page, "Mesa").click();
  await expect(list(page, "Mesa")).toBeVisible();
  await expect.poll(() => fits(page, "Mesa")).toBe(true);
  await expect(option(page, "Mesa 40")).toBeInViewport();
});

test("inside the dialog the list is on top, and Esc closes only the list", async ({ page }) => {
  await open(page);
  await page.getByTestId("open").click();
  await box(page, "Motivo").click();
  await option(page, "Vencido").click();
  await expect(box(page, "Motivo")).toHaveText("Vencido");

  await box(page, "Motivo").click();
  await page.keyboard.press("Escape");
  await expect(list(page, "Motivo")).toHaveCount(0);
  await expect(page.getByRole("dialog", { name: "Excluir o prato?" })).toBeVisible();
});

test("the list takes the colors of the dark theme", async ({ page }) => {
  await open(page);
  await page.evaluate(() => (document.documentElement.dataset.theme = "dark"));
  await box(page, "Fruta").click();
  await expect(list(page, "Fruta")).toHaveCSS("background-color", "rgb(11, 17, 32)");
});
