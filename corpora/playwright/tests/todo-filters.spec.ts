import { expect, test } from "@playwright/test";
import { addItems, durations, open, save } from "./helpers";

const cases = durations(17, 12, 400, 2500);

test.describe("filters", () => {
  for (const [index, ms] of cases.entries()) {
    test(`filter case ${index}`, async ({ page }) => {
      const count = 3 + (index % 4);
      await open(page, ms);
      await addItems(page, count);
      await page.getByRole("checkbox", { name: "toggle task 0" }).check();
      await page.getByRole("button", { name: "Done" }).click();
      await expect(page.locator("#list li:not(.hidden)")).toHaveCount(1);
      await page.getByRole("button", { name: "Open" }).click();
      await expect(page.locator("#list li:not(.hidden)")).toHaveCount(count - 1);
      await save(page, count);
    });
  }
});
