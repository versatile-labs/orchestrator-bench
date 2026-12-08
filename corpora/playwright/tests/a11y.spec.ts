import { test } from "@playwright/test";
import { addItems, durations, open, save } from "./helpers";

const cases = durations(53, 10, 100, 900);

for (const [index, ms] of cases.entries()) {
  test(`a11y case ${index}`, async ({ page }) => {
    const count = 2 + (index % 6);
    await open(page, ms);
    await addItems(page, count);
    await save(page, count);
  });
}
