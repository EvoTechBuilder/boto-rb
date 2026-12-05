import { test, expect } from "@playwright/test";
import { botoRequests, recordMutations, recorded } from "./support.js";

test("modal and tabs live in the browser: no request to the server, enter and leave classes", async ({ page }) => {
  const requests = botoRequests(page);
  await page.goto("/modal");
  await recordMutations(page, "[data-test=modal]");

  await page.getByTestId("open-modal").click();
  await expect(page.getByTestId("modal")).toBeVisible();
  await page.getByTestId("tab-b").click();
  await expect(page.getByTestId("tab-content")).toHaveText("Conteúdo da aba B");
  await page.getByTestId("tab-c").click();
  await expect(page.getByTestId("tab-content")).toHaveText("Conteúdo da aba C");
  await page.getByTestId("close-modal").click();
  await expect(page.getByTestId("modal")).toHaveCount(0);

  const seen = await recorded(page);
  expect(seen.some((state) => state.classes.includes("fade-in"))).toBe(true);
  expect(seen.some((state) => state.leaving && state.classes.includes("fade-out"))).toBe(true);
  expect(requests.filter((request) => request.url.includes("/_boto/web"))).toEqual([]);
});
