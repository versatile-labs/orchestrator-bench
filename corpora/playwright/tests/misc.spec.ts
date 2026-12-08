import { expect, test } from "@playwright/test";
import { addItems, durations, open, save } from "./helpers";

const cases = durations(59, 14, 200, 2500);

for (const [index, ms] of cases.entries()) {
  test(`misc case ${index}`, async ({ page }) => {
    await open(page, ms);
    await addItems(page, 1 + (index % 3), "misc");
    await save(page, 1 + (index % 3));
  });
}

test("misc skipped on purpose", async ({ page }) => {
  test.skip(true, "kept to prove skips are reported the same way");
  await page.goto("/");
  await expect(page.locator("h1")).toHaveText("Tasks");
});
