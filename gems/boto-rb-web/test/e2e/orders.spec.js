import { test, expect } from "@playwright/test";
import { gotoLive, recordMutations, recorded } from "./support.js";

const ORDER = "[data-test=order]";

test("two pages share the live list over SSE; enter, leave and reorder animate", async ({ browser }) => {
  const writer = await browser.newPage();
  const reader = await browser.newPage();
  await writer.goto("/orders");
  await gotoLive(reader, "/orders");

  await recordMutations(reader, ORDER);
  const start = await reader.getByTestId("order").count();

  // Two orders are left after the removal, so the reversal has something to move whatever ran before.
  for (let i = 0; i < 3; i += 1) await writer.getByTestId("add-order").click();
  await expect(reader.getByTestId("order")).toHaveCount(start + 3);
  const entered = await recorded(reader);
  expect(entered.some((state) => state.classes.includes("fade-in"))).toBe(true);

  await writer.getByTestId("remove-first").click();
  await expect(reader.getByTestId("order")).toHaveCount(start + 2);
  const left = await recorded(reader);
  expect(left.some((state) => state.leaving && state.classes.includes("fade-out"))).toBe(true);

  const firstBefore = await reader.getByTestId("order").first().textContent();
  await writer.getByTestId("reverse-order").click();
  await expect(reader.getByTestId("order").first()).not.toHaveText(firstBefore);
  const moved = await recorded(reader);
  expect(moved.some((state) => state.transform !== "")).toBe(true);
  // The FLIP ends by clearing the inline transform, so the elements go back to their own place.
  await expect
    .poll(() => reader.evaluate((selector) => [...document.querySelectorAll(selector)].some((el) => el.style.transform !== ""), ORDER))
    .toBe(false);
});
