import { api } from '$lib/api';
import { novelsApi } from './index';

/**
 * A check on a plugin's site. Most checks are a script the site runs in the visitor's browser and pass by themselves:
 * the app first lets a hidden web view load the address for up to 15 s (nothing is clicked or solved) and, if the
 * page is no longer a check, the caller retries without the user seeing anything. Only otherwise the visible check
 * window opens. Resolves true when the call should be retried.
 */
export async function passCheck(url: string): Promise<boolean> {
  if (await silentCheck(url)) return true;
  return api.openChallenge(url);
}

/** Only the hidden attempt (global search never pops a window). */
export async function silentCheck(url: string): Promise<boolean> {
  return novelsApi.passCheck(url).catch(() => false);
}

/**
 * The address of the browser check a failed download's message names ("<host> is showing a Cloudflare check. Pass it
 * at <url>"), or null when the failure was something else.
 */
export function checkInDownloadError(message: string | null | undefined): string | null {
  const m = /Cloudflare check\. Pass it at (https?:\/\/\S+)/.exec(message ?? '');
  return m ? m[1]! : null;
}
