import { test } from "@playwright/test";
import { addItems, durations, open, save } from "./helpers";

const cases = durations(37, 6, 800, 3000);

test.describe.serial("settings flow", () => {
  for (const [index, ms] of cases.entries()) {
    test(`settings step ${index}`, async ({ page }) => {
      await open(page, ms);
      await addItems(page, index + 1, "setting");
      await save(page, index + 1);
    });
  }
});
