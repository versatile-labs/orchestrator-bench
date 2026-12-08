import { expect, type Page } from "@playwright/test";

/** Seeded durations in milliseconds, skewed towards lowMs with a tail up to highMs. */
export function durations(seed: number, count: number, lowMs: number, highMs: number): number[] {
  let state = seed >>> 0;
  const next = () => {
    state = (state + 0x6d2b79f5) >>> 0;
    let t = state;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
  return Array.from({ length: count }, () => Math.round(lowMs * Math.pow(highMs / lowMs, next() ** 2)));
}

/** Opens the app with a simulated save latency. */
export async function open(page: Page, delayMs: number): Promise<void> {
  await page.goto(`/?delay=${delayMs}`);
}

/** Adds count tasks through the input and checks the open counter. */
export async function addItems(page: Page, count: number, prefix = "task"): Promise<void> {
  const input = page.getByLabel("New task");
  for (let i = 0; i < count; i++) {
    await input.fill(`${prefix} ${i}`);
    await input.press("Enter");
  }
  await expect(page.locator("#count")).toHaveText(`${count} open`);
}

/** Clicks Save and waits for the simulated backend to answer. */
export async function save(page: Page, count: number): Promise<void> {
  await page.getByRole("button", { name: "Save" }).click();
  await expect(page.getByRole("status")).toHaveText(`saved ${count}`, { timeout: 30_000 });
}
