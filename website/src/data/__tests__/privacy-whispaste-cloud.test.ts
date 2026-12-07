import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';

// §27 der Datenschutzerklärung beschreibt WhisPaste Cloud (Transkription im
// Abo): Zugangsschlüssel über api.whispaste.de, Audio direkt an Soniox
// (EU-Region), ersatzweise an ElevenLabs (USA) auf Grundlage des Data Privacy
// Framework und der Standardvertragsklauseln, Training bei ElevenLabs
// abgeschaltet. Jede Sprachfassung muss diese Punkte nennen. Je Sprache die
// feste Überschrift von §27 plus die Schlüsselwörter; geprüft wird der Text
// von der Überschrift bis zum Ende des Abschnitts.
const FILES: Record<string, { path: string; heading: string; keys: string[] }> = {
  de: { path: 'src/pages/datenschutz.astro', heading: '27. WhisPaste Cloud (Transkription im Abo)', keys: ['Soniox', 'ElevenLabs', 'EU-Region', 'USA', 'Data Privacy Framework', 'Standardvertragsklauseln', 'api.whispaste.de', 'Training'] },
  en: { path: 'src/pages/en/privacy.astro', heading: '27. WhisPaste Cloud (Transcription by Subscription)', keys: ['Soniox', 'ElevenLabs', 'EU region', 'USA', 'Data Privacy Framework', 'Standard Contractual Clauses', 'api.whispaste.de', 'training'] },
  es: { path: 'src/legal/privacy/es.html', heading: '27. WhisPaste Cloud (transcripción por suscripción)', keys: ['Soniox', 'ElevenLabs', 'región de la UE', 'EE.&nbsp;UU.', 'Data Privacy Framework', 'cláusulas contractuales tipo', 'api.whispaste.de', 'entrenamiento'] },
  fr: { path: 'src/legal/privacy/fr.html', heading: '27. WhisPaste Cloud (transcription par abonnement)', keys: ['Soniox', 'ElevenLabs', 'région UE', 'États-Unis', 'Data Privacy Framework', 'clauses contractuelles types', 'api.whispaste.de', 'entraînement'] },
  it: { path: 'src/legal/privacy/it.html', heading: '27. WhisPaste Cloud (trascrizione in abbonamento)', keys: ['Soniox', 'ElevenLabs', 'regione UE', 'USA', 'Data Privacy Framework', 'clausole contrattuali tipo', 'api.whispaste.de', 'addestramento'] },
  pt: { path: 'src/legal/privacy/pt.html', heading: '27. WhisPaste Cloud (transcrição por assinatura)', keys: ['Soniox', 'ElevenLabs', 'região da UE', 'EUA', 'Data Privacy Framework', 'cláusulas contratuais padrão', 'api.whispaste.de', 'treinamento'] },
  ru: { path: 'src/legal/privacy/ru.html', heading: '27. WhisPaste Cloud (транскрибация по подписке)', keys: ['Soniox', 'ElevenLabs', 'регион ЕС', 'США', 'Data Privacy Framework', 'стандартные договорные оговорки', 'api.whispaste.de', 'обучения'] },
  zh: { path: 'src/legal/privacy/zh.html', heading: '27. WhisPaste Cloud（订阅制转写）', keys: ['Soniox', 'ElevenLabs', '欧盟区域', '美国', 'Data Privacy Framework', '标准合同条款', 'api.whispaste.de', '训练'] },
};

describe('Datenschutz §27: WhisPaste Cloud', () => {
  for (const [lang, { path, heading, keys }] of Object.entries(FILES)) {
    it(`${lang} nennt Soniox, ElevenLabs, Übermittlungsgrundlagen, Schnittstelle und Training`, () => {
      const text = readFileSync(path, 'utf8');
      const start = text.indexOf(heading);
      expect(start, `${lang}: Abschnitt 27 fehlt`).toBeGreaterThan(-1);
      const end = text.indexOf('</section>', start);
      expect(end, `${lang}: Abschnittsende fehlt`).toBeGreaterThan(start);
      const section = text.slice(start, end);
      for (const key of keys) expect(section, `${lang}: ${key}`).toContain(key);
    });
  }
});

// §28 beschreibt Kundenkonto und Abo von WhisPaste Cloud: Konto auf
// api.whispaste.de, Gerätezugänge 365 Tage, Sitzungs-Cookie nach TDDDG,
// Kauf über Apple oder Paddle (Merchant of Record), Abo-Status bei RevenueCat
// (USA) auf Grundlage der Standardvertragsklauseln. Jede Sprachfassung muss
// diese Punkte nennen; geprüft wird wie oben der Text des Abschnitts.
const ACCOUNT: Record<string, { path: string; heading: string; scc: string }> = {
  de: { path: FILES.de.path, heading: '28. Kundenkonto und Abo (WhisPaste Cloud)', scc: 'Standardvertragsklauseln' },
  en: { path: FILES.en.path, heading: '28. Customer Account and Subscription (WhisPaste Cloud)', scc: 'Standard Contractual Clauses' },
  es: { path: FILES.es.path, heading: '28. Cuenta de cliente y suscripción (WhisPaste Cloud)', scc: 'cláusulas contractuales tipo' },
  fr: { path: FILES.fr.path, heading: '28. Compte client et abonnement (WhisPaste Cloud)', scc: 'clauses contractuelles types' },
  it: { path: FILES.it.path, heading: '28. Account cliente e abbonamento (WhisPaste Cloud)', scc: 'clausole contrattuali tipo' },
  pt: { path: FILES.pt.path, heading: '28. Conta de cliente e assinatura (WhisPaste Cloud)', scc: 'cláusulas contratuais padrão' },
  ru: { path: FILES.ru.path, heading: '28. Учётная запись клиента и подписка (WhisPaste Cloud)', scc: 'стандартные договорные оговорки' },
  zh: { path: FILES.zh.path, heading: '28. 客户账户与订阅（WhisPaste Cloud）', scc: '标准合同条款' },
};
const ACCOUNT_KEYS = ['id="whispaste-cloud-konto"', 'RevenueCat', 'Paddle', 'Merchant of Record', 'Apple', 'api.whispaste.de', '365', 'TDDDG'];

describe('Datenschutz §28: Kundenkonto und Abo von WhisPaste Cloud', () => {
  for (const [lang, { path, heading, scc }] of Object.entries(ACCOUNT)) {
    it(`${lang} nennt RevenueCat, Paddle, Apple, Gerätezugänge, Cookie und Standardvertragsklauseln`, () => {
      const text = readFileSync(path, 'utf8');
      const start = text.indexOf('<section id="whispaste-cloud-konto">');
      expect(start, `${lang}: Abschnitt 28 fehlt`).toBeGreaterThan(-1);
      const end = text.indexOf('</section>', start);
      expect(end, `${lang}: Abschnittsende fehlt`).toBeGreaterThan(start);
      const section = text.slice(start, end);
      expect(section, `${lang}: Überschrift`).toContain(heading);
      for (const key of [...ACCOUNT_KEYS, scc]) expect(section, `${lang}: ${key}`).toContain(key);
    });
  }
});

// §29 beschreibt Sync & Teams: Abgleich von Textbausteinen und Wörterbuch über
// api.whispaste.de, nicht Ende-zu-Ende verschlüsselt, Löschvermerke 90 Tage,
// höchstens 50 Mitglieder und Einladungen je Team. Je Sprache der Begriff für
// „Ende-zu-Ende“; geprüft wird wie oben der Text des Abschnitts.
const SYNC: Record<string, { path: string; heading: string; e2e: string }> = {
  de: { path: FILES.de.path, heading: '29. Sync &amp; Teams (WhisPaste Cloud)', e2e: 'Ende-zu-Ende' },
  en: { path: FILES.en.path, heading: '29. Sync &amp; Teams (WhisPaste Cloud)', e2e: 'end-to-end' },
  es: { path: FILES.es.path, heading: '29. Sync &amp; Teams (WhisPaste Cloud)', e2e: 'de extremo a extremo' },
  fr: { path: FILES.fr.path, heading: '29. Sync &amp; Teams (WhisPaste Cloud)', e2e: 'de bout en bout' },
  it: { path: FILES.it.path, heading: '29. Sync &amp; Teams (WhisPaste Cloud)', e2e: 'end-to-end' },
  pt: { path: FILES.pt.path, heading: '29. Sync &amp; Teams (WhisPaste Cloud)', e2e: 'de ponta a ponta' },
  ru: { path: FILES.ru.path, heading: '29. Sync &amp; Teams (WhisPaste Cloud)', e2e: 'сквозным шифрованием' },
  zh: { path: FILES.zh.path, heading: '29. Sync &amp; Teams（WhisPaste Cloud）', e2e: '端到端' },
};
const SYNC_KEYS = ['Sync &amp; Teams', 'api.whispaste.de', 'netcup', '90', '50', '10'];

describe('Datenschutz §29: Sync & Teams (WhisPaste Cloud)', () => {
  for (const [lang, { path, heading, e2e }] of Object.entries(SYNC)) {
    it(`${lang} nennt Server, fehlende Ende-zu-Ende-Verschlüsselung, Löschvermerke und Teamgrenzen`, () => {
      const text = readFileSync(path, 'utf8');
      const start = text.indexOf('<section id="whispaste-cloud-sync">');
      expect(start, `${lang}: Abschnitt 29 fehlt`).toBeGreaterThan(-1);
      const end = text.indexOf('</section>', start);
      expect(end, `${lang}: Abschnittsende fehlt`).toBeGreaterThan(start);
      const section = text.slice(start, end);
      expect(section, `${lang}: Überschrift`).toContain(heading);
      for (const key of [...SYNC_KEYS, e2e]) expect(section, `${lang}: ${key}`).toContain(key);
    });
  }
});
