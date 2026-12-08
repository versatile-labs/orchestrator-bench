import { expect, test } from "@playwright/test";
import { addItems, durations, open } from "./helpers";

const queries = ["task", "1", "2", "3", "x", "task 4", "TASK", "ta", "k 0", "none"];
const cases = durations(29, queries.length * 3, 100, 1500);

for (const [index, ms] of cases.entries()) {
  const query = queries[index % queries.length];
  test(`search "${query}" round ${Math.floor(index / queries.length)}`, async ({ page }) => {
    await open(page, ms);
    await addItems(page, 6);
    await page.getByLabel("Search").fill(query);
    const expected = Array.from({ length: 6 }, (_, i) => `task ${i}`).filter((t) => t.includes(query.toLowerCase())).length;
    await expect(page.locator("#list li:not(.hidden)")).toHaveCount(expected);
    await page.waitForTimeout(ms);
  });
}
