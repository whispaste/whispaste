import { expect, test, type Page } from '@playwright/test';

// /privacy/ is the language-neutral privacy address the Microsoft Store listing links to
// (src/pages/privacy.astro). It answered 404 and failed Store certification 10.5.1 (#2306);
// it must stay reachable and forward to the privacy policy in the visitor's language.

async function withLanguages(page: Page, languages: string[]) {
  await page.addInitScript((langs) => {
    Object.defineProperty(navigator, 'languages', { get: () => langs });
    Object.defineProperty(navigator, 'language', { get: () => langs[0] });
  }, languages);
}

test('/privacy/ answers 200', async ({ request }) => {
  const res = await request.get('/privacy/');
  expect(res.status()).toBe(200);
  const html = await res.text();
  expect(html).toContain('noindex');
  expect(html).toContain('/en/privacy/');
});

for (const [langs, path] of [
  [['en-US'], '/en/privacy/'],
  [['de-DE', 'en'], '/datenschutz/'],
  [['fr-FR'], '/fr/privacy/'],
  [['pl-PL'], '/en/privacy/'],
] as const) {
  test(`/privacy/ with ${langs[0]} lands on ${path}`, async ({ page }) => {
    await withLanguages(page, [...langs]);
    const res = await page.goto('/privacy/');
    expect(res?.status()).toBe(200);
    await page.waitForURL((url) => url.pathname === path);
    await expect(page.locator('h1').first()).toBeVisible();
  });
}

test('/privacy/ without JavaScript lands on the English policy', async ({ browser }) => {
  const context = await browser.newContext({ javaScriptEnabled: false });
  const page = await context.newPage();
  await page.goto('/privacy/');
  await page.waitForURL((url) => url.pathname === '/en/privacy/');
  await context.close();
});
