import { test, expect } from "@playwright/test";
import { botoRequests } from "./support.js";

test("increment runs on the fake transport: the counter moves and nothing leaves for /_boto/web", async ({ page }) => {
  const requests = botoRequests(page);
  await page.goto("/fake-transport");

  await page.getByTestId("increment").click();
  await expect(page.getByTestId("count")).toHaveText("Contador: 1");
  await page.getByTestId("increment").click();
  await expect(page.getByTestId("count")).toHaveText("Contador: 2");

  expect(requests.filter((request) => request.url.includes("/_boto/web"))).toEqual([]);
});
