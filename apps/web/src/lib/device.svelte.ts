/**
 * The visitor's device, for the header popover, the download page, the showcase and the features table.
 * Everything is prerendered as "unknown" (every platform listed); the browser narrows it after hydration, so the
 * pages are complete without JavaScript and nothing is sent anywhere.
 */

export type DeviceKey =
  | 'iphone'
  | 'ipad'
  | 'android'
  | 'androidtv'
  | 'mac-arm'
  | 'mac-intel'
  | 'mac-unknown'
  | 'windows'
  | 'linux'
  | 'unknown';

/** The six platform groups the site talks about (a Mac is one group whatever its chip). */
export type DeviceGroup = 'iphone' | 'android' | 'androidtv' | 'mac' | 'windows' | 'linux';

export const groupOf = (d: DeviceKey): DeviceGroup | null =>
  d === 'unknown' ? null : d === 'ipad' ? 'iphone' : d.startsWith('mac') ? 'mac' : (d as DeviceGroup);

type UAData = {
  platform?: string;
  getHighEntropyValues?: (h: string[]) => Promise<{ architecture?: string }>;
};

/** Reads the user agent. Pure apart from `navigator`, so it can run in a test with a stub. */
export function detectDevice(nav: {
  userAgent?: string;
  platform?: string;
  maxTouchPoints?: number;
  userAgentData?: UAData;
}): DeviceKey {
  const ua = nav.userAgent ?? '';
  const plat = nav.userAgentData?.platform ?? nav.platform ?? '';
  if (/android/i.test(ua))
    return /\btv\b|\baft[a-z]+|bravia|googletv|smart-tv/i.test(ua) ? 'androidtv' : 'android';
  if (/iphone|ipod/i.test(ua)) return 'iphone';
  if (/ipad/i.test(ua) || (/Macintosh/.test(ua) && (nav.maxTouchPoints ?? 0) > 1)) return 'ipad';
  if (/mac/i.test(plat) || /Macintosh/.test(ua)) return 'mac-unknown';
  if (/win/i.test(plat) || /Windows/.test(ua)) return 'windows';
  if (/linux|x11|cros/i.test(plat + ua)) return 'linux';
  return 'unknown';
}

class Device {
  key = $state<DeviceKey>('unknown');
  /** True once the browser has been asked; before that every page shows its "all devices" state. */
  ready = $state(false);
  private started = false;

  /** Runs once per page load, in the browser only. */
  start() {
    if (this.started || typeof navigator === 'undefined') return;
    this.started = true;
    const nav = navigator as Navigator & { userAgentData?: UAData };
    this.key = detectDevice(nav);
    this.ready = true;
    if (this.key !== 'mac-unknown') return;
    // A Mac does not say which chip it has in the user agent: ask the high-entropy hint, then the GPU name.
    try {
      const gl = document.createElement('canvas').getContext('webgl');
      const ext = gl?.getExtension('WEBGL_debug_renderer_info');
      const r = ext && gl ? String(gl.getParameter(ext.UNMASKED_RENDERER_WEBGL)) : '';
      if (/Apple M\d/.test(r)) this.key = 'mac-arm';
      else if (/Intel|AMD|Radeon/i.test(r)) this.key = 'mac-intel';
    } catch {
      /* no WebGL: keep asking the user */
    }
    nav.userAgentData
      ?.getHighEntropyValues?.(['architecture'])
      .then((v) => {
        if (v.architecture === 'arm') this.key = 'mac-arm';
        else if (v.architecture === 'x86') this.key = 'mac-intel';
      })
      .catch(() => {});
  }
}

export const device = new Device();
