import { test, expect } from "@playwright/test";

test("typing during a pending save keeps the focus, the caret, the text and the spinner animation", async ({ page }) => {
  await page.goto("/form");
  const name = page.getByTestId("name");
  await name.fill("Ana Lima");
  await name.evaluate((el) => {
    el.focus();
    el.setSelectionRange(3, 3);
  });

  // Hold the save so the typing happens while its answer is on its way.
  let release;
  const held = new Promise((resolve) => {
    release = resolve;
  });
  let announceSent;
  const sent = new Promise((resolve) => {
    announceSent = resolve;
  });
  await page.route("**/_boto/web", async (route) => {
    if (route.request().postDataJSON().action === "save") {
      announceSent();
      await held;
    }
    await route.continue();
  });

  await page.keyboard.type("X");
  await sent;
  await page.evaluate(() => {
    const [animation] = document.querySelector("[data-test=spinner]").getAnimations();
    window.__spinner = { animation, time: animation.currentTime };
  });
  await page.keyboard.type("Z");
  release();

  await expect(page.getByTestId("saved-at")).toContainText("Salvo às");
  await page.waitForTimeout(600); // the debounced save that the second key started
  await page.unroute("**/_boto/web");

  await expect(name).toHaveValue("AnaXZ Lima");
  await expect(name).toBeFocused();
  expect(await name.evaluate((el) => el.selectionStart)).toBe(5);

  const spinner = await page.evaluate(() => {
    const [animation] = document.querySelector("[data-test=spinner]").getAnimations();
    return { same: animation === window.__spinner.animation, advanced: animation.currentTime > window.__spinner.time };
  });
  expect(spinner).toEqual({ same: true, advanced: true });
});

test("text typed before the component mounts is kept and saved", async ({ page }) => {
  // Hold the component module, so the typing happens before the mount.
  let release;
  const held = new Promise((resolve) => {
    release = resolve;
  });
  await page.route("**/components/*.js", async (route) => {
    await held;
    await route.continue();
  });
  await page.goto("/form");
  const name = page.getByTestId("name");
  await name.fill("Ana");
  const saved = page.waitForRequest((request) => request.url().endsWith("/_boto/web") && request.postDataJSON().action === "save");
  release();

  await saved;
  await expect(page.getByTestId("saved-at")).toContainText("Salvo às");
  await expect(name).toHaveValue("Ana");
});

test("a select bound with [(model)] keeps the option the user picks and starts on the state's", async ({ page }) => {
  await page.goto("/form");
  const size = page.getByTestId("size");
  await expect(size).toHaveValue("2");

  await size.selectOption("3");

  await expect(page.getByTestId("size-label")).toHaveText("Tamanho: 3");
  await expect(size).toHaveValue("3");
});
