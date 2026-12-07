/**
 * platforms.ts — Single Source of Truth for platform/store metadata.
 *
 * Three public exports:
 *   1. `detectOs(input)` — pure function, no DOM, testable.
 *   2. `STORES` — static per-platform metadata (download URLs, product IDs,
 *      review URLs, store-listing flags).
 *   3. `resolvePrimary(os)` — returns the primary `PlatformOffer` for a given OS.
 *
 * Consumers (StoreButton, MacStoreButton, AppleButton, Layout head-script,
 * platform.ts) read exclusively from this file — no literal URLs or product
 * IDs elsewhere.
 */

// ---------------------------------------------------------------------------
// Types
// ---------------------------------------------------------------------------

export type Os = 'windows' | 'macos' | 'linux' | 'unknown';

export interface PlatformOffer {
  /** Primary download URL for this platform. */
  downloadUrl: string;
  /** Machine-readable architecture identifiers (e.g. ["arm64"]). */
  arch: string[];
  /**
   * Human-readable architecture label for display purposes.
   * Empty string when no single-arch label is needed (multi-arch or unknown).
   * Example: "Apple Silicon (arm64)" for the macOS DMG.
   */
  archLabel: string;
  /** Store product ID (e.g. MS Store ID). Empty string if not applicable. */
  storeProductId: string;
  /**
   * Review / rating URL for this platform's store.
   * Empty string when no valid store listing exists.
   */
  reviewUrl: string;
  /**
   * Whether an official store listing exists for this platform.
   * false = direct download only; do not link to a store listing page.
   */
  hasStoreListing: boolean;
}

// ---------------------------------------------------------------------------
// Input shape for detectOs — allows injecting UA data without DOM access
// ---------------------------------------------------------------------------

export interface OsDetectionInput {
  /** `navigator.userAgent` string. */
  userAgent: string;
  /**
   * Optional platform string from `navigator.userAgentData.platform`
   * (User-Agent Client Hints API). Presence takes priority over UA sniffing.
   */
  uadPlatform?: string | undefined;
}

// ---------------------------------------------------------------------------
// detectOs — pure function, no DOM access
// ---------------------------------------------------------------------------

/**
 * Detect the host OS from the supplied UA information.
 *
 * Priority: User-Agent Client Hints (`uadPlatform`) → UA string regex.
 * Mobile devices (iPhone, iPad, Android) always resolve to `'unknown'`
 * because WhisPaste is a desktop app and should not show download CTAs for
 * mobile visitors.
 *
 * @param input - `{ userAgent, uadPlatform? }`
 * @returns `'windows' | 'macos' | 'linux' | 'unknown'`
 */
export function detectOs(input: OsDetectionInput): Os {
  const { userAgent, uadPlatform } = input;

  // Mobile guard: never claim a desktop OS for phone/tablet agents.
  if (/iPhone|iPad|iPod|Android/.test(userAgent)) {
    return 'unknown';
  }

  // User-Agent Client Hints take priority (Chromium-based browsers).
  if (uadPlatform) {
    const p = uadPlatform.toLowerCase();
    if (p === 'macos') return 'macos';
    if (p === 'windows') return 'windows';
    if (p === 'linux') return 'linux';
  }

  // Classic UA regex fallback.
  if (/Macintosh|MacIntel|Mac OS X/.test(userAgent)) return 'macos';
  if (/Windows/.test(userAgent)) return 'windows';
  if (/Linux/.test(userAgent)) return 'linux';

  return 'unknown';
}

// ---------------------------------------------------------------------------
// STORES — central store/platform metadata
// ---------------------------------------------------------------------------

const GITHUB_RELEASE_BASE =
  'https://github.com/whispaste/whispaste/releases/latest/download';

export const GITHUB_REPO_URL = 'https://github.com/whispaste/whispaste';

export const MS_STORE_PRODUCT_ID = '9p22jvkrq2v0';
export const MS_STORE_URL = `https://apps.microsoft.com/detail/${MS_STORE_PRODUCT_ID}`;
export const MS_STORE_REVIEW_URL = `https://apps.microsoft.com/detail/${MS_STORE_PRODUCT_ID}?activetab=pivot:reviewsTab`;

/** App Store Connect app ID — https://apps.apple.com/app/id6795319409 */
export const MAC_APP_STORE_ID = '6795319409';
export const MAC_APP_STORE_URL = `https://apps.apple.com/app/id${MAC_APP_STORE_ID}`;
export const MAC_APP_STORE_REVIEW_URL = `${MAC_APP_STORE_URL}?action=write-review`;

export const MACOS_DMG_URL = `${GITHUB_RELEASE_BASE}/WhisPaste-macos-arm64.dmg`;

/** Direct GitHub download for the Windows installer (.exe). */
export const WINDOWS_SETUP_URL = `${GITHUB_RELEASE_BASE}/WhisPaste-Setup.exe`;

/** Standalone diagnostics tool for Windows. */
export const DIAGNOSE_WINDOWS_URL = `${GITHUB_RELEASE_BASE}/WhisPaste-Diagnose.exe`;

/** Standalone diagnostics tool for macOS. */
export const DIAGNOSE_MACOS_URL = `${GITHUB_RELEASE_BASE}/WhisPaste-Diagnose-macOS.dmg`;

/** Direct GitHub download for the Linux AppImage (x86_64, self-contained). */
export const LINUX_APPIMAGE_URL = `${GITHUB_RELEASE_BASE}/WhisPaste-linux-x64.AppImage`;

/**
 * Direct GitHub download for the Linux .deb package (Ubuntu 26.04 or newer,
 * glibc 2.43, x86_64). Only Ubuntu is verified; Debian stable ships an older
 * glibc, so the site does not promise Debian.
 */
export const LINUX_DEB_URL = `${GITHUB_RELEASE_BASE}/WhisPaste-linux-x64.deb`;

/**
 * Static per-platform metadata.
 *
 * `windows`: Microsoft Store is the primary distribution channel.
 * `macos`: Mac App Store is the primary distribution channel (since v1.2.67,
 *   Aug 2026). The GitHub DMG (arm64, `MACOS_DMG_URL`) remains available as a
 *   secondary/free direct-download path — same two-tier pattern as Windows.
 * `linux`: GitHub AppImage (x86_64, self-contained, no install step). A .deb
 *   is also published (`LINUX_DEB_URL`) for users who prefer a system package;
 *   building from source remains available as a secondary option on the
 *   download page.
 */
export const STORES: Record<Exclude<Os, 'unknown'>, PlatformOffer> = {
  windows: {
    downloadUrl: MS_STORE_URL,
    arch: ['x64'],
    archLabel: '',
    storeProductId: MS_STORE_PRODUCT_ID,
    reviewUrl: MS_STORE_REVIEW_URL,
    hasStoreListing: true,
  },
  macos: {
    downloadUrl: MAC_APP_STORE_URL,
    arch: ['arm64'],
    /**
     * Human-readable architecture label shown next to the macOS download.
     * Only one build exists — Apple Silicon (arm64). No Intel/x64 build.
     * The i18n counterpart is `platform.macos.archLabel` (DE+EN).
     */
    archLabel: 'Apple Silicon (arm64)',
    storeProductId: MAC_APP_STORE_ID,
    reviewUrl: MAC_APP_STORE_REVIEW_URL,
    hasStoreListing: true,
  },
  linux: {
    downloadUrl: LINUX_APPIMAGE_URL,
    arch: ['x64'],
    archLabel: '',
    storeProductId: '',
    // No Linux app store listing exists. Review action is a GitHub star.
    reviewUrl: GITHUB_REPO_URL,
    hasStoreListing: false,
  },
};

// ---------------------------------------------------------------------------
// resolvePrimary — picks the right offer for a detected OS
// ---------------------------------------------------------------------------

/**
 * Returns the `PlatformOffer` for the given OS.
 * Falls back to the Windows offer for `'unknown'` (widest reach).
 * This function is used at render time by components, not for gating.
 */
export function resolvePrimary(os: Os): PlatformOffer {
  if (os === 'unknown') return STORES.windows;
  return STORES[os];
}

/**
 * Fragment of the visitor's own card on the download page (`#windows`,
 * `#macos`, `#linux`). The card ids in DownloadPage.astro match these names.
 * Unknown OS: empty string, the page opens at the top with every card.
 * Hero and Pricing append it to their "/download" link (issue #245).
 */
export function downloadAnchor(os: Os): string {
  return os === 'unknown' ? '' : `#${os}`;
}

// ---------------------------------------------------------------------------
// Package-manager channels — SSoT for Scoop / winget / Homebrew
// ---------------------------------------------------------------------------

export type PkgManagerId =
  | 'scoop'
  | 'winget'
  | 'homebrew'
  | 'aur'
  | 'flathub'
  | 'snap'
  | 'chocolatey';

export interface PkgManagerChannel {
  /** Unique identifier for this channel. */
  id: PkgManagerId;
  /** Human-readable brand name for display/SEO (e.g. "Homebrew", "winget"). */
  name: string;
  /**
   * Whether this channel is live/published.
   * false → channel not yet published; must NOT be rendered on the website.
   * Guards winget and Homebrew until they are submitted and verified.
   */
  live: boolean;
  /** Platform this channel targets. */
  platform: Exclude<Os, 'unknown'>;
  /** Install/update commands shown verbatim in the code block. */
  commands: string[];
  /**
   * Bilingual comment line displayed above the commands (code-block header).
   * Keyed by locale so both DE and EN pages can read from the same source.
   */
  comment: { de: string; en: string };
  /**
   * Setup/install URL for the package manager itself (not for WhisPaste) —
   * target of the "never used this manager?" onboarding help link.
   */
  managerInstallUrl: string;
  /**
   * Public store listing of WhisPaste in this channel (e.g. snapcraft.io).
   * Optional: only channels with a browsable listing page set it; the
   * download page then links it next to the commands.
   */
  listingUrl?: string;
  /**
   * Optional i18n key of a short hint below the commands (e.g. why the Snap
   * needs its connect commands). Absent → no hint.
   */
  noteKey?: string;
}

/**
 * Package-manager channels for WhisPaste.
 *
 * Consumers (download.astro, en/download.astro) import this array and call
 * getLivePkgManagers() — no literal commands or channel names elsewhere.
 *
 * live: true  → rendered on the download page immediately.
 * live: false → channel not yet published; suppressed by getLivePkgManagers().
 *               Flip to true once the channel is verified and live.
 */
export const PKG_MANAGERS: PkgManagerChannel[] = [
  {
    id: 'scoop',
    name: 'Scoop',
    live: true,
    platform: 'windows',
    commands: [
      'scoop bucket add whispaste https://github.com/whispaste/scoop-bucket',
      'scoop install whispaste',
    ],
    comment: { de: '# Windows · Scoop', en: '# Windows · Scoop' },
    managerInstallUrl: 'https://scoop.sh',
  },
  {
    id: 'winget',
    name: 'winget',
    live: false,
    platform: 'windows',
    commands: ['winget install whispaste.whispaste'],
    comment: { de: '# Windows · winget', en: '# Windows · winget' },
    managerInstallUrl:
      'https://learn.microsoft.com/windows/package-manager/winget/',
  },
  {
    id: 'homebrew',
    name: 'Homebrew',
    live: true,
    platform: 'macos',
    commands: [
      'brew install --cask whispaste/tap/whispaste',
    ],
    comment: { de: '# macOS · Homebrew', en: '# macOS · Homebrew' },
    managerInstallUrl: 'https://brew.sh',
  },
  {
    id: 'aur',
    name: 'AUR',
    live: false,
    platform: 'linux',
    commands: ['yay -S whispaste'],
    comment: { de: '# Linux · AUR', en: '# Linux · AUR' },
    managerInstallUrl: 'https://wiki.archlinux.org/title/AUR_helpers',
  },
  {
    id: 'flathub',
    name: 'Flathub',
    live: false,
    platform: 'linux',
    commands: ['flatpak install flathub io.github.whispaste.WhisPaste'],
    comment: { de: '# Linux · Flathub', en: '# Linux · Flathub' },
    managerInstallUrl: 'https://flatpak.org/setup/',
  },
  {
    id: 'snap',
    name: 'Snap',
    // Live since 1.5.6 (Snap Store revision 3, latest/stable, amd64; #3286).
    live: true,
    platform: 'linux',
    // audio-record and uinput are not auto-connected by snapd: without them
    // there is no microphone and Auto-Paste only copies (plug names from
    // packaging/snap/snapcraft.yaml, same commands the app shows, #3055).
    commands: [
      'sudo snap install whispaste',
      'sudo snap connect whispaste:audio-record',
      'sudo snap connect whispaste:uinput',
    ],
    comment: { de: '# Linux · Snap', en: '# Linux · Snap' },
    managerInstallUrl: 'https://snapcraft.io/docs/installing-snapd',
    listingUrl: 'https://snapcraft.io/whispaste',
    noteKey: 'download.pkg.note.snap',
  },
  {
    id: 'chocolatey',
    name: 'Chocolatey',
    live: false,
    platform: 'windows',
    commands: ['choco install whispaste'],
    comment: { de: '# Windows · Chocolatey', en: '# Windows · Chocolatey' },
    managerInstallUrl: 'https://chocolatey.org/install',
  },
];

/**
 * Returns only the live/published package-manager channels.
 * Use this to filter what gets rendered on the website — channels with
 * live: false are not yet published and must not appear on the page.
 */
export function getLivePkgManagers(): PkgManagerChannel[] {
  return PKG_MANAGERS.filter((ch) => ch.live);
}

/** One platform's live package-manager channels, for grouped rendering. */
export interface PkgManagerPlatformGroup {
  platform: Exclude<Os, 'unknown'>;
  channels: PkgManagerChannel[];
}

const PLATFORM_ORDER: Exclude<Os, 'unknown'>[] = ['windows', 'macos', 'linux'];

/**
 * Returns the live/published package-manager channels grouped by platform,
 * in the fixed order Windows → macOS → Linux. Platforms with no live
 * channel are omitted. Consumed by a follow-up issue (branded, grouped
 * rendering) — this only provides and tests the data shape.
 */
export function getLivePkgManagersGroupedByPlatform(): PkgManagerPlatformGroup[] {
  const live = getLivePkgManagers();
  return PLATFORM_ORDER.map((platform) => ({
    platform,
    channels: live.filter((ch) => ch.platform === platform),
  })).filter((group) => group.channels.length > 0);
}
