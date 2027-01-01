/**
 * What to offer each visitor: for every device, the file to download, how to install it and a short note. Built from
 * the build-time release data (`DownloadData`), so every button points straight at a release file; without data
 * (offline build, rate limit) it falls back to the stable "latest release" pages.
 * Only the plain builds are linked, never a `*-Friends*` asset.
 */
import type { DeviceGroup, DeviceKey } from './device.svelte.ts';
import { hasLinux, type DesktopRelease, type Release } from './releases.ts';
import { links, sideStoreAddSource, sideStoreInstall, obtainiumAdd, obtainiumFilter } from './site.ts';

export type FileInfo = { url: string; size: number; name: string };

/** The small, serialisable slice of the release data every page needs (the popover lives in the header). */
export type DownloadData = {
  ios: { version: string; build: number | null; file: FileInfo } | null;
  android: { version: string; build: number | null; file: FileInfo; tvFile: FileInfo | null } | null;
  desktop: DesktopRelease | null;
};

export const emptyDownloads: DownloadData = { ios: null, android: null, desktop: null };

export function slimDownloads(
  ios: Release | null,
  android: Release | null,
  desktop: DesktopRelease | null,
): DownloadData {
  const f = (a: { url: string; size: number; name: string }): FileInfo => ({
    url: a.url,
    size: a.size,
    name: a.name,
  });
  return {
    ios: ios ? { version: ios.version, build: ios.build, file: f(ios.asset) } : null,
    android: android
      ? {
          version: android.version,
          build: android.build,
          file: f(android.asset),
          tvFile: android.tvAsset ? f(android.tvAsset) : null,
        }
      : null,
    desktop,
  };
}

export type Action = { label: string; file: string; href: string; primary?: boolean; external?: boolean };
export type Step = { text: string; code?: string };

export type DeviceCard = {
  group: DeviceGroup;
  /** Short name used in lists. */
  name: string;
  kicker: string;
  title: string;
  lead: string;
  actions: Action[];
  /** A highlighted hint under the buttons. */
  help?: string;
  stepsTitle: string;
  steps: Step[];
  notes: string[];
  /** Header popover: one line under the button, and extra links. */
  popNote: string;
  extras: { label: string; href: string }[];
  /** True when the card is about to show a QR code for a visitor on another device. */
  qr: boolean;
};

const base = (url: string) => decodeURIComponent(url.split('/').pop() ?? url);

/** Icon paths for the six groups (24×24 viewBox, stroke). */
export const deviceIcons: Record<DeviceGroup, string> = {
  iphone: 'M8 2h8a2 2 0 012 2v16a2 2 0 01-2 2H8a2 2 0 01-2-2V4a2 2 0 012-2zM11 18h2',
  android: 'M8 2h8a2 2 0 012 2v16a2 2 0 01-2 2H8a2 2 0 01-2-2V4a2 2 0 012-2zM11 18h2',
  androidtv: 'M4 4h16a2 2 0 012 2v9a2 2 0 01-2 2H4a2 2 0 01-2-2V6a2 2 0 012-2zM8 21h8',
  mac: 'M5 5h14a1 1 0 011 1v9H4V6a1 1 0 011-1zM2 18h20',
  windows: 'M4 4h16a1 1 0 011 1v10a1 1 0 01-1 1H4a1 1 0 01-1-1V5a1 1 0 011-1zM9 20h6M12 16v4',
  linux: 'M4 4h16a1 1 0 011 1v14a1 1 0 01-1 1H4a1 1 0 01-1-1V5a1 1 0 011-1zM7 9l3 3-3 3M12 15h5',
};
export const tabletIcon = 'M5 2h14a2 2 0 012 2v16a2 2 0 01-2 2H5a2 2 0 01-2-2V4a2 2 0 012-2zM11 18h2';

export const groupNames: Record<DeviceGroup, string> = {
  iphone: 'iPhone & iPad',
  android: 'Android',
  androidtv: 'Android TV',
  mac: 'Mac',
  windows: 'Windows',
  linux: 'Linux',
};

/** "an iPhone", "Windows": how the page names the visitor's device in a sentence. */
export const deviceSentence: Record<Exclude<DeviceKey, 'unknown'>, string> = {
  iphone: 'an iPhone',
  ipad: 'an iPad',
  android: 'an Android phone',
  androidtv: 'an Android TV',
  'mac-arm': 'a Mac with Apple Silicon',
  'mac-intel': 'an Intel Mac',
  'mac-unknown': 'a Mac',
  windows: 'Windows',
  linux: 'Linux',
};

const mobileVersion = (v: { version: string; build: number | null } | null) => (v ? v.version : '');

export function deviceCard(key: Exclude<DeviceKey, 'unknown'>, d: DownloadData): DeviceCard {
  const ios = d.ios;
  const and = d.android;
  const desk = d.desktop;
  const ipaFile = ios?.file.name ?? 'Yorin.ipa';
  const iosVer = mobileVersion(ios);
  const apkUrl = and?.file.url ?? links.androidLatest;
  const tvUrl = and?.tvFile?.url ?? and?.file.url ?? links.androidLatest;
  const apkName = and?.file.name ?? 'Yorin-arm64.apk';
  const tvName = and?.tvFile?.name ?? 'Yorin-armeabi-v7a.apk';
  /** The Downloader app's code (go.aftvnews.com) for the newest TV APK; yorin.app/tv leads to the same file. */
  const tvCode = '2326377';
  const andVer = mobileVersion(and);
  const deskUrl = (a: { url: string } | null | undefined) => a?.url ?? desk?.url ?? links.desktopLatest;
  const deskName = (a: { url: string } | null | undefined, fallback: string) => (a ? base(a.url) : fallback);
  const ver = (s: string) => (s ? ` · ${s}` : '');

  const sideSteps: Step[] = [
    { text: 'Set up SideStore on this device. It takes about ten minutes, once.' },
    { text: 'Tap Install with SideStore. SideStore opens and installs Yorin.' },
    {
      text: 'Open Yorin. With a free Apple ID, keep SideStore refreshed: it re-signs Yorin every 7 days, in the background.',
    },
    { text: 'New versions arrive inside Yorin.' },
  ];
  const macSteps: Step[] = [
    { text: 'Open the .dmg and drag Yorin to Applications.' },
    {
      text: 'The first time, macOS may say it cannot check the app. Open System Settings › Privacy & Security and choose Open Anyway (macOS 15 and later), or right-click Yorin and choose Open (macOS 14 and earlier).',
    },
    { text: 'That is all: Yorin updates itself from now on.' },
  ];
  const dmgArm: Action = {
    label: 'Download for Mac',
    file: deskName(desk?.macArm, 'Apple Silicon .dmg'),
    href: deskUrl(desk?.macArm),
    primary: true,
  };
  const dmgIntel = (label: string, primary = false): Action => ({
    label,
    file: deskName(desk?.macIntel, 'Intel .dmg'),
    href: deskUrl(desk?.macIntel),
    primary,
  });
  const none = { qr: false, help: undefined as string | undefined };

  switch (key) {
    case 'iphone':
    case 'ipad': {
      const pad = key === 'ipad';
      return {
        group: 'iphone',
        name: groupNames.iphone,
        kicker: pad ? 'For your iPad' : 'For your iPhone',
        title: 'Install with SideStore',
        lead: pad
          ? 'The same app as on iPhone, with room for two-page spreads, a sidebar and the keyboard.'
          : 'Yorin is not in the App Store. SideStore installs it with your own Apple ID, and Yorin keeps itself up to date after that.',
        actions: [
          {
            label: 'Install with SideStore',
            file: `${ipaFile}${ver(iosVer)}`,
            href: sideStoreInstall,
            primary: true,
          },
          ...(pad
            ? []
            : [
                {
                  label: 'Add the Yorin source to SideStore',
                  file: 'Updates show up in SideStore too',
                  href: sideStoreAddSource,
                },
              ]),
          {
            label: `Download ${ipaFile}`,
            file: 'For AltStore or other sideloading tools',
            href: ios?.file.url ?? links.iosIpa,
          },
        ],
        ...none,
        stepsTitle: 'Four steps, the first one once',
        steps: sideSteps,
        notes: pad
          ? [
              'Already have Yorin on your iPhone? Sign in with your Yorin account and the iPad sets itself up.',
            ]
          : ['New to SideStore? Its own guide at docs.sidestore.io walks you through the setup.'],
        popNote: pad
          ? 'On iPad you get two-page spreads and a sidebar. Setting up SideStore takes about ten minutes, once.'
          : 'First time? Setting up SideStore takes about ten minutes, once. Yorin updates itself after that.',
        extras: [{ label: 'SideStore setup steps', href: '/download#steps' }],
      };
    }
    case 'android':
      return {
        group: 'android',
        name: groupNames.android,
        kicker: 'For your Android phone',
        title: 'Download the APK',
        lead: 'One file, and Yorin tells you when a new version is out.',
        actions: [
          { label: 'Download APK', file: `${apkName}${ver(andVer)}`, href: apkUrl, primary: true },
          { label: 'Add to Obtainium', file: `Filter: ${obtainiumFilter}`, href: obtainiumAdd },
        ],
        qr: false,
        help: `If Android says "App not installed", your phone runs 32-bit Android: get ${tvName} instead (under Other platforms). Android TV needs it too; Send to TV then moves your library from this phone.`,
        stepsTitle: 'Three steps',
        steps: [
          { text: 'Download the APK and open it.' },
          { text: 'If Android asks, allow your browser to install apps.' },
          {
            text: 'Play Protect may warn about an app from outside Google Play. Every release is signed with the same key; choose to install anyway.',
          },
        ],
        notes: ['Android 8 or later, 64-bit.'],
        popNote: `Older or 32-bit phones and Android TV: get ${tvName} (under Other platforms).`,
        extras: [{ label: 'Follow updates with Obtainium', href: obtainiumAdd }],
      };
    case 'androidtv':
      return {
        group: 'androidtv',
        name: groupNames.androidtv,
        kicker: 'For your Android TV',
        title: 'Download the TV APK',
        lead: 'The Android app with a home screen built for the remote.',
        actions: [{ label: 'Download TV APK', file: `${tvName}${ver(andVer)}`, href: tvUrl, primary: true }],
        qr: false,
        help: 'Already using Yorin on your phone? After installing, use Send to TV on the phone to move your library across in one go.',
        stepsTitle: 'Four steps',
        steps: [
          { text: 'On the TV, install Downloader (by AFTVnews) from the app store.' },
          { text: `In Downloader, type the code ${tvCode} and press Go, or enter yorin.app/tv.` },
          { text: 'Allow installs from Downloader when the TV asks, then choose Install.' },
          { text: 'Open Yorin from your apps row.' },
        ],
        notes: ['Books stay on your phone, tablet and computer; the TV is for manga, anime, movies and TV.'],
        popNote: `On the TV, open the Downloader app and type ${tvCode}. Already on your phone? Send to TV moves your library across.`,
        extras: [],
      };
    case 'mac-arm':
      return {
        group: 'mac',
        name: groupNames.mac,
        kicker: 'For your Mac with Apple Silicon',
        title: 'Download for Mac',
        lead: 'We checked: this Mac has an Apple chip. macOS 12 or later.',
        actions: [dmgArm, { ...dmgIntel('Intel Mac instead?') }],
        ...none,
        stepsTitle: 'Three steps',
        steps: macSteps,
        notes: [],
        popNote: 'We checked: your Mac has an Apple chip. macOS 12 or later.',
        extras: [{ label: 'Intel Mac? Get the Intel .dmg', href: deskUrl(desk?.macIntel) }],
      };
    case 'mac-intel':
      return {
        group: 'mac',
        name: groupNames.mac,
        kicker: 'For your Intel Mac',
        title: 'Download for Mac',
        lead: 'We checked: this Mac has an Intel processor. macOS 12 or later.',
        actions: [
          dmgIntel('Download for Mac', true),
          { ...dmgArm, label: 'Apple Silicon instead?', primary: false },
        ],
        ...none,
        stepsTitle: 'Three steps',
        steps: macSteps,
        notes: [],
        popNote: 'We checked: your Mac has an Intel processor. macOS 12 or later.',
        extras: [{ label: 'Apple Silicon? Get the arm64 .dmg', href: deskUrl(desk?.macArm) }],
      };
    case 'mac-unknown':
      return {
        group: 'mac',
        name: groupNames.mac,
        kicker: 'For your Mac',
        title: 'Which chip does it have?',
        lead: 'Your browser keeps the chip to itself, so pick the one this Mac has.',
        actions: [
          { ...dmgArm, label: 'Apple Silicon (M1 or newer)', primary: true },
          dmgIntel('Intel', true),
        ],
        qr: false,
        help: 'Not sure? Apple menu › About This Mac. "Chip: Apple M…" means Apple Silicon; "Processor: Intel" means Intel.',
        stepsTitle: 'Three steps',
        steps: macSteps,
        notes: [],
        popNote:
          'Not sure? Apple menu › About This Mac. "Chip: Apple M…" means Apple Silicon; "Processor: Intel" means Intel.',
        extras: [],
      };
    case 'windows':
      return {
        group: 'windows',
        name: groupNames.windows,
        kicker: 'For your Windows PC',
        title: 'Download for Windows',
        lead: 'Windows 10 or 11, 64-bit. Installs for you alone, no admin rights needed.',
        actions: [
          {
            label: 'Download for Windows',
            file: deskName(desk?.windows, 'Yorin_x64-setup.exe'),
            href: deskUrl(desk?.windows),
            primary: true,
          },
        ],
        ...none,
        stepsTitle: 'Three steps',
        steps: [
          { text: 'Run the installer.' },
          { text: 'If SmartScreen says "Windows protected your PC", choose More info › Run anyway.' },
          { text: 'That is all: Yorin updates itself from now on.' },
        ],
        notes: [],
        popNote: 'Windows 10 or 11, 64-bit. No admin rights needed.',
        extras: [],
      };
    case 'linux': {
      const ready = hasLinux(desk);
      const appImage = desk?.appImage;
      const deb = desk?.deb;
      const appName = deskName(appImage, 'Yorin_x64.AppImage');
      const debName = deskName(deb, 'Yorin_x64.deb');
      if (!ready) {
        const href = desk?.url ?? links.desktopLatest;
        return {
          group: 'linux',
          name: groupNames.linux,
          kicker: 'For Linux',
          title: 'Linux comes with the next release',
          lead: 'The Linux packages are built after the Mac and Windows ones. They will be on the release page as soon as they are ready.',
          actions: [
            { label: 'Open the latest release', file: 'On GitHub', href, primary: true, external: true },
          ],
          ...none,
          stepsTitle: 'Two ways, when it is out',
          steps: [
            { text: 'Make the AppImage executable, then run it.' },
            { text: 'Or install the .deb on Debian and Ubuntu.' },
          ],
          notes: [],
          popNote: 'The Linux packages come with the next release. Check the release page.',
          extras: [],
        };
      }
      return {
        group: 'linux',
        name: groupNames.linux,
        kicker: 'For Linux',
        title: 'Download for Linux',
        lead: 'An AppImage that runs on most distributions and updates itself, or a .deb for Debian and Ubuntu.',
        actions: [
          ...(appImage
            ? [{ label: 'Download AppImage', file: appName, href: appImage.url, primary: true }]
            : []),
          ...(deb ? [{ label: 'Download .deb', file: debName, href: deb.url, primary: !appImage }] : []),
        ],
        ...none,
        stepsTitle: 'Two ways',
        steps: [
          { text: 'Make the AppImage executable, then run it:', code: `chmod +x ${appName}` },
          {
            text: 'Or install the .deb. It updates when you install the next one.',
            code: `sudo apt install ./${debName}`,
          },
        ],
        notes: [],
        popNote: 'The AppImage updates itself. On Debian or Ubuntu you can use the .deb instead.',
        extras: deb && appImage ? [{ label: 'Get the .deb', href: deb.url }] : [],
      };
    }
  }
}

/** A representative key for each group, used when the visitor picks a group by hand. */
export const keyForGroup: Record<DeviceGroup, Exclude<DeviceKey, 'unknown'>> = {
  iphone: 'iphone',
  android: 'android',
  androidtv: 'androidtv',
  mac: 'mac-unknown',
  windows: 'windows',
  linux: 'linux',
};

export const groups: DeviceGroup[] = ['iphone', 'android', 'androidtv', 'mac', 'windows', 'linux'];

/** The one-line file summary for "Other platforms" lists. */
export function otherLine(group: DeviceGroup, d: DownloadData): { line: string; file: string } {
  switch (group) {
    case 'iphone':
      return { line: 'With SideStore, free.', file: `${d.ios?.file.name ?? 'Yorin.ipa'} with SideStore` };
    case 'android':
      return { line: 'Android 8 or later, 64-bit.', file: d.android?.file.name ?? 'Yorin-arm64.apk' };
    case 'androidtv':
      return {
        line: 'For older or 32-bit phones and Android TV.',
        file: d.android?.tvFile?.name ?? 'Yorin-armeabi-v7a.apk',
      };
    case 'mac':
      return { line: 'macOS 12 or later.', file: 'Apple Silicon or Intel .dmg' };
    case 'windows':
      return {
        line: 'Windows 10 or 11, 64-bit.',
        file: d.desktop?.windows ? base(d.desktop.windows.url) : 'Installer (.exe)',
      };
    case 'linux':
      return {
        line: 'x64. AppImage or .deb.',
        file: hasLinux(d.desktop) ? 'AppImage or .deb' : 'Coming with the next release',
      };
  }
}

/** The files behind each "Other platforms" card. */
export function otherFiles(
  group: DeviceGroup,
  d: DownloadData,
): { label: string; file: string; href: string }[] {
  const desk = d.desktop;
  const a = (label: string, file: string, href: string) => ({ label, file, href });
  switch (group) {
    case 'iphone':
      return [
        a('Install with SideStore', d.ios?.file.name ?? 'Yorin.ipa', sideStoreInstall),
        a('Download the IPA', 'For AltStore or other tools', d.ios?.file.url ?? links.iosIpa),
      ];
    case 'android':
      return [
        a(
          'Download APK',
          d.android?.file.name ?? 'Yorin-arm64.apk',
          d.android?.file.url ?? links.androidLatest,
        ),
      ];
    case 'androidtv':
      return [
        a(
          'Download TV APK',
          d.android?.tvFile?.name ?? 'Yorin-armeabi-v7a.apk',
          d.android?.tvFile?.url ?? d.android?.file.url ?? links.androidLatest,
        ),
      ];
    case 'mac':
      return [
        a(
          'Apple Silicon',
          desk?.macArm ? base(desk.macArm.url) : 'Apple Silicon .dmg',
          desk?.macArm?.url ?? desk?.url ?? links.desktopLatest,
        ),
        a(
          'Intel',
          desk?.macIntel ? base(desk.macIntel.url) : 'Intel .dmg',
          desk?.macIntel?.url ?? desk?.url ?? links.desktopLatest,
        ),
      ];
    case 'windows':
      return [
        a(
          'Installer',
          desk?.windows ? base(desk.windows.url) : 'Installer (.exe)',
          desk?.windows?.url ?? desk?.url ?? links.desktopLatest,
        ),
      ];
    case 'linux': {
      if (!hasLinux(desk))
        return [
          a(
            'Latest release on GitHub',
            'Linux packages come with the next release',
            desk?.url ?? links.desktopLatest,
          ),
        ];
      return [
        ...(desk?.appImage ? [a('AppImage', base(desk.appImage.url), desk.appImage.url)] : []),
        ...(desk?.deb ? [a('Debian and Ubuntu', base(desk.deb.url), desk.deb.url)] : []),
      ];
    }
  }
}

export const latestLine = (d: DownloadData): string => {
  const parts: string[] = [];
  if (d.ios || d.android) parts.push(`iPhone and Android ${(d.ios ?? d.android)!.version}`);
  if (d.desktop) parts.push(`desktop ${d.desktop.version}`);
  return parts.length ? `Latest: ${parts.join(' · ')}` : 'Always the latest release, straight from GitHub';
};

export type OtherCard = {
  id: DeviceGroup | 'desktop';
  name: string;
  line: string;
  /** What the header popover shows under the name. */
  file: string;
  files: { label: string; file: string; href: string }[];
  icon: DeviceGroup;
};

/**
 * The "Other platforms" cards: desktop is one card (Mac, Windows and Linux files together), everything else one each.
 * `current` is the visitor's own group; a desktop visitor already has their file in the main card.
 */
export function otherCards(current: DeviceGroup | null, d: DownloadData): OtherCard[] {
  const desk: DeviceGroup[] = ['mac', 'windows', 'linux'];
  const out: OtherCard[] = [];
  for (const g of groups) {
    if (desk.includes(g)) {
      if (g !== 'mac' || (current && desk.includes(current))) continue;
      out.push({
        id: 'desktop',
        name: 'Desktop',
        line: 'Mac, Windows and Linux. Updates itself.',
        file: 'Mac, Windows and Linux',
        icon: 'mac',
        files: desk.flatMap((x) =>
          otherFiles(x, d).map((f) => ({ ...f, label: `${groupNames[x]}: ${f.label}` })),
        ),
      });
      continue;
    }
    if (g === current) continue;
    out.push({
      id: g,
      name: groupNames[g],
      line: otherLine(g, d).line,
      file: otherLine(g, d).file,
      icon: g,
      files: otherFiles(g, d),
    });
  }
  return out;
}
