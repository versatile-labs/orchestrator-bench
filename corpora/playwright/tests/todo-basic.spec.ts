import { test } from "@playwright/test";
import { addItems, durations, open, save } from "./helpers";

const cases = durations(11, 20, 150, 1200);

for (const [index, ms] of cases.entries()) {
  test(`todo-basic case ${index}`, async ({ page }) => {
    const count = 2 + (index % 6);
    await open(page, ms);
    await addItems(page, count);
    await save(page, count);
  });
}
