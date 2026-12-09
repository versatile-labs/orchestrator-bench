import { test } from "@playwright/test";
import { addItems, durations, open, save } from "./helpers";

const cases = durations(31, 8, true);

for (const [index, ms] of cases.entries()) {
  test(`reports case ${index}`, async ({ page }) => {
    const count = 2 + (index % 6);
    await open(page, ms);
    await addItems(page, count);
    await save(page, count);
  });
}
