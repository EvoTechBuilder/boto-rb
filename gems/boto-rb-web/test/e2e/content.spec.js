import { test, expect } from "@playwright/test";
import { botoRequests } from "./support.js";

test("the content a page writes in a card's tag follows the page and survives the card's own redraw", async ({ page }) => {
  const requests = botoRequests(page);
  await page.goto("/note");
  const card = page.locator("boto-card");
  await expect(card.getByTestId("note-text")).toHaveText("Pedido 42");
  await expect(page.getByTestId("outside")).toHaveText("Fora: Pedido 42");

  await card.getByTestId("rename").click();
  await expect(card.getByTestId("note-text")).toHaveText("Pedido 43");
  await expect(page.getByTestId("outside")).toHaveText("Fora: Pedido 43");
  expect(requests.some((request) => request.url.includes("/_boto/web"))).toBe(true);

  await card.getByTestId("note-input").fill("Pedido 44");
  await expect(page.getByTestId("outside")).toHaveText("Fora: Pedido 44");

  await card.getByTestId("card-bump").click();
  await expect(card.getByTestId("card-clicks")).toHaveText("Cliques: 1");
  await expect(card.getByTestId("note-text")).toHaveText("Pedido 44");
  await expect(card.getByTestId("note-input")).toHaveValue("Pedido 44");
});
