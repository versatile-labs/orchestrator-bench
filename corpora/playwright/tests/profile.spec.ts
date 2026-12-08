import { test } from "@playwright/test";
import { addItems, durations, open, save } from "./helpers";

test.describe.configure({ mode: "serial" });

const cases = durations(43, 5, 800, 3500);

for (const [index, ms] of cases.entries()) {
  test(`profile step ${index}`, async ({ page }) => {
    await open(page, ms);
    await addItems(page, 2, "profile");
    await save(page, 2);
  });
}
