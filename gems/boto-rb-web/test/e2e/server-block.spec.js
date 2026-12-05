import { test, expect } from "@playwright/test";
import { botoRequests } from "./support.js";

test("add-item asks the server for the shipping block only; the page is not fetched again", async ({ page }) => {
  const requests = botoRequests(page);
  const documents = [];
  page.on("request", (request) => {
    if (request.resourceType() === "document") documents.push(request.url());
  });

  await page.goto("/server-block");
  await expect(page.getByTestId("shipping")).toHaveText("Frete: 10");
  const before = requests.length;
  const documentsBefore = documents.length;

  await page.getByTestId("add-item").click();
  await expect(page.getByTestId("shipping")).toHaveText("Frete: 12");
  await expect(page.getByTestId("count")).toHaveText("Itens: 1");

  expect(requests.slice(before).map((request) => request.kind)).toEqual(["block"]);
  expect(documents.slice(documentsBefore)).toEqual([]);
});
