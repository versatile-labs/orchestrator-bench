import { test } from "@playwright/test";
import { addItems, durations, open, save } from "./helpers";

const cases = durations(23, 25, 1500, 6500);

for (const [index, ms] of cases.entries()) {
  test(`checkout case ${index}`, async ({ page }) => {
    const count = 2 + (index % 6);
    await open(page, ms);
    await addItems(page, count);
    await save(page, count);
  });
}
