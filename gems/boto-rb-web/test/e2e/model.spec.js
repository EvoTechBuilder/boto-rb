import { test, expect } from "@playwright/test";
import { botoRequests } from "./support.js";

test("a field's model and the page's state follow each other, both ways", async ({ page }) => {
  const requests = botoRequests(page);
  await page.goto("/field");
  const field = page.locator("boto-text-field");
  const input = field.getByTestId("field-input");
  await expect(input).toHaveValue("Ana");
  await expect(page.getByTestId("echo")).toHaveText("Ana");

  await input.fill("Caio");
  await expect(page.getByTestId("echo")).toHaveText("Caio");

  await page.getByTestId("page-rename").click();
  await expect(input).toHaveValue("Bia");
  await expect(page.getByTestId("echo")).toHaveText("Bia");

  await field.getByTestId("field-clear").click();
  await expect(page.getByTestId("echo")).toHaveText("");
  await expect(input).toHaveValue("");
  expect(requests.some((request) => request.url.includes("/_boto/web") && request.kind === "action")).toBe(true);
});
