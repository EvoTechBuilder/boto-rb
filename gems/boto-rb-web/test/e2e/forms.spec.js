import { test, expect } from "@playwright/test";
import { botoRequests } from "./support.js";

const FORM = "/dishes/new";

async function fillValidDish(page) {
  await page.locator("#dish_name").fill("Risoto");
  await page.locator("#dish_quantity").fill("2");
  await page.locator("#dish_category").selectOption("main");
}

test("typing the name updates the preview on the page, without a request to the server", async ({ page }) => {
  await page.goto(FORM);
  const requests = botoRequests(page);

  await page.locator("#dish_name").fill("Risoto");

  await expect(page.locator("#preview")).toHaveText("Risoto");
  expect(requests.filter((request) => request.method === "POST")).toEqual([]);
});

test("the inputs carry the restrictions of the schema: number with min, required, and a checkbox without required", async ({ page }) => {
  await page.goto(FORM);

  const quantity = page.locator("#dish_quantity");
  await expect(quantity).toHaveAttribute("type", "number");
  await expect(quantity).toHaveAttribute("min", "1");
  await expect(quantity).toHaveAttribute("required", "");

  await expect(page.locator("#dish_vegan")).toHaveAttribute("type", "checkbox");
  await expect(page.locator("#dish_vegan")).not.toHaveAttribute("required", "");

  // The prompt is the first option, empty, and it is the one selected at the start.
  await expect(page.locator("#dish_category")).toHaveValue("");
  await expect(page.locator("#dish_category option").first()).toHaveText("Escolha");
});

test("a required field left empty is blocked by the browser: no navigation and no request", async ({ page }) => {
  await page.goto(FORM);
  const requests = botoRequests(page);
  await page.locator("#dish_name").fill("Risoto");
  await page.locator("#dish_category").selectOption("main");

  await page.getByRole("button", { name: "Salvar" }).click();

  await expect(page.locator("#dish_quantity:invalid")).toHaveCount(1);
  await expect(page).toHaveURL(/\/dishes\/new$/);
  // Give a request that the browser would have sent the time to appear.
  await page.waitForTimeout(300);
  expect(requests.filter((request) => request.method === "POST")).toEqual([]);
});

test("a name the endpoint refuses shows its message by the field, focuses it and marks it invalid", async ({ page }) => {
  await page.goto(FORM);
  await fillValidDish(page);
  await page.locator("#dish_name").fill("taken");

  await page.getByRole("button", { name: "Salvar" }).click();

  const error = page.locator("#dish_name-error");
  await expect(error).toHaveText("is taken");
  await expect(error).toBeVisible();
  await expect(page.locator("#dish_name")).toBeFocused();
  await expect(page.locator("#dish_name")).toHaveAttribute("aria-invalid", "true");
  await expect(page).toHaveURL(/\/dishes\/new$/);
});

test("a valid dish is saved and the page navigates", async ({ page }) => {
  await page.goto(FORM);
  await fillValidDish(page);

  await page.getByRole("button", { name: "Salvar" }).click();

  await expect(page).toHaveURL(/\/cart$/);
});
