import { test, expect } from "@playwright/test";
import { botoRequests } from "./support.js";

test("cart: adds, applies a coupon, shows an invalid coupon, removes an item", async ({ page }) => {
  const requests = botoRequests(page);
  await page.goto("/cart");

  await page.getByTestId("add-1").click();
  await page.getByTestId("add-2").click();
  await expect(page.getByTestId("cart-item")).toHaveCount(2);
  await expect(page.getByTestId("total")).toHaveText("Total: R$ 16,50");

  await page.getByTestId("coupon").fill("BLACK10");
  const before = requests.length;
  await page.getByTestId("apply-coupon").click();
  await expect(page.getByTestId("discount")).toHaveText("Desconto: R$ 10,00");
  await expect(page.getByTestId("total")).toHaveText("Total: R$ 6,50");
  // The total is computed in the browser: the discount came back in the answer, so only the action went out.
  const sent = requests.slice(before).filter((request) => request.kind !== null);
  expect(sent.map((request) => request.kind)).toEqual(["action"]);

  await page.getByTestId("coupon").fill("NOPE");
  await page.getByTestId("apply-coupon").click();
  await expect(page.getByTestId("coupon-error")).toHaveText("Cupom inválido");
  await expect(page.getByTestId("total")).toHaveText("Total: R$ 16,50");

  await page.getByTestId("remove-item").first().click();
  await expect(page.getByTestId("cart-item")).toHaveCount(1);
  await expect(page.getByTestId("total")).toHaveText("Total: R$ 4,00");
});

test("apply button is disabled while the coupon action is pending", async ({ page }) => {
  await page.goto("/cart");
  await page.getByTestId("add-1").click();
  await page.getByTestId("coupon").fill("BLACK10");

  let release;
  const held = new Promise((resolve) => {
    release = resolve;
  });
  await page.route("**/_boto/web", async (route) => {
    if (route.request().postDataJSON().action === "apply_coupon") await held;
    await route.continue();
  });

  await page.getByTestId("apply-coupon").click();
  await expect(page.getByTestId("apply-coupon")).toBeDisabled();
  release();
  await expect(page.getByTestId("apply-coupon")).toBeEnabled();
  await expect(page.getByTestId("discount")).toHaveText("Desconto: R$ 10,00");
  await page.unroute("**/_boto/web");
});

test("a field being typed keeps its text and its focus when the answer changes the elements before it", async ({ page }) => {
  await page.goto("/cart");
  let release;
  const held = new Promise((resolve) => {
    release = resolve;
  });
  await page.route("**/_boto/web", async (route) => {
    await held;
    await route.continue();
  });

  await page.getByTestId("add-1").click();
  await page.getByTestId("coupon").focus();
  await page.keyboard.type("BLA");
  release();
  await expect(page.getByTestId("cart-item")).toHaveCount(1);
  await expect(page.getByTestId("coupon")).toBeFocused();
  await page.keyboard.type("CK10");

  await expect(page.getByTestId("coupon")).toHaveValue("BLACK10");
  await page.unroute("**/_boto/web");
});

test("a click before the component's module loads runs once it mounts", async ({ page }) => {
  let release;
  const held = new Promise((resolve) => {
    release = resolve;
  });
  await page.route("**/boto-web/components/**", async (route) => {
    await held;
    await route.continue();
  });

  await page.goto("/cart");
  await page.getByTestId("add-1").click();
  release();

  await expect(page.getByTestId("cart-item")).toHaveCount(1);
  await page.unroute("**/boto-web/components/**");
});
