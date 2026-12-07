/**
 * Guards for the terms of service of WhisPaste Cloud (AGB).
 *
 * German (src/pages/agb.astro, address /agb/) is binding and the address is
 * set as the terms link in the purchase flow; every other locale serves a
 * translated fragment (src/legal/terms/<lang>.html) at /<lang>/terms/. Each
 * language must exist, keep the same fifteen numbered sections, say that the
 * German text is binding and carry the core facts of the offer: price,
 * quota, the two sellers and the link to the privacy policy.
 */
import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { PROVIDER_NAME_PLACEHOLDER } from "../../src/legal/entity.ts";
import { i18n } from "../../src/scripts/i18n.ts";
import { SUPPORTED_LOCALES, pathForSlug, type Locale } from "../../src/scripts/locales.ts";
import { LEGAL_PAGES } from "../check-legal-entity.mjs";

const SRC = fileURLToPath(new URL("../../src/", import.meta.url));
const SECTIONS = 15;

function sourceOf(lang: Locale): string {
  return lang === "de"
    ? join(SRC, "pages", "agb.astro")
    : join(SRC, "legal", "terms", `${lang}.html`);
}

/** Price as each language writes it; the quota and sellers are the same everywhere. */
const PRICE: Record<Locale, string> = {
  de: "6,99",
  en: "6.99",
  es: "6,99",
  pt: "6,99",
  it: "6,99",
  ru: "6,99",
  zh: "6.99",
  fr: "6,99",
};

function h2s(text: string): string[] {
  return [...text.matchAll(/<h2[^>]*>([\s\S]*?)<\/h2>/g)].map((m) => m[1].trim());
}

describe("terms of service (AGB)", () => {
  it("live at /agb/ in German and /<lang>/terms/ everywhere else", () => {
    expect(pathForSlug("de", "terms")).toBe("/agb/");
    for (const lang of SUPPORTED_LOCALES.filter((l) => l !== "de")) {
      expect(pathForSlug(lang, "terms")).toBe(`/${lang}/terms/`);
    }
  });

  it("are part of the post-build legal page check in every language", () => {
    expect(LEGAL_PAGES).toContain("agb");
    for (const lang of SUPPORTED_LOCALES.filter((l) => l !== "de")) {
      expect(LEGAL_PAGES).toContain(`${lang}/terms`);
    }
  });

  for (const lang of SUPPORTED_LOCALES) {
    describe(lang, () => {
      it("has the page texts for title, meta, breadcrumb and footer", () => {
        for (const key of ["meta.title.terms", "meta.description.terms", "terms.title", "breadcrumb.terms", "footer.terms"]) {
          expect(i18n[lang][key], `${lang}: ${key}`).toBeTruthy();
        }
      });

      it(`has the ${SECTIONS} numbered core sections`, async () => {
        const headings = h2s(await readFile(sourceOf(lang), "utf8"));
        expect(headings).toHaveLength(SECTIONS);
        headings.forEach((heading, i) => expect(heading, heading).toMatch(new RegExp(`^${i + 1}\\.\\s`)));
      });

      it("names provider, price, quota, sellers and the privacy policy", async () => {
        const text = await readFile(sourceOf(lang), "utf8");
        const provider = lang === "de" ? "{PROVIDER_NAME}" : PROVIDER_NAME_PLACEHOLDER;
        expect(text.split(provider).length - 1, "provider name once").toBe(1);
        expect(text).toContain("Pappelweg 27");
        expect(text).toContain("kontakt@whispaste.de");
        expect(text).toContain(PRICE[lang]);
        expect(text).toContain("700");
        expect(text).toContain("Paddle.com Market Ltd");
        expect(text).toContain("https://www.paddle.com/legal/buyer-terms");
        expect(text).toContain("https://www.apple.com/legal/internet-services/itunes/dev/stdeula/");
        expect(text).toContain("Soniox");
        expect(text).toContain("ElevenLabs");
        const privacy = lang === "de" ? "/datenschutz/" : `/${lang}/privacy/`;
        expect(text).toContain(`href="${privacy}"`);
      });

      if (lang !== "de") {
        it("says first that the German version is binding", async () => {
          const text = await readFile(sourceOf(lang), "utf8");
          const first = text.trimStart().split("\n")[0];
          expect(first).toMatch(/^<p class="legal-note">/);
          expect(first).toContain('href="/agb/"');
        });
      }
    });
  }
});
