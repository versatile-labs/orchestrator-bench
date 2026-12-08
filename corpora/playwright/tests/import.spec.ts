import { test } from "@playwright/test";
import { addItems, durations, open, save } from "./helpers";

const cases = durations(41, 4, 11000, 15000);

for (const [index, ms] of cases.entries()) {
  test(`import case ${index}`, async ({ page }) => {
    const count = 2 + (index % 6);
    await open(page, ms);
    await addItems(page, count);
    await save(page, count);
  });
}
