import { describe, expect, it } from 'vitest';
import { checkInDownloadError } from './challenge';

describe('checkInDownloadError', () => {
  it('reads the check address out of a failed download', () => {
    expect(
      checkInDownloadError(
        'novels.example.org is showing a Cloudflare check. Pass it at https://novels.example.org/',
      ),
    ).toBe('https://novels.example.org/');
  });
  it('ignores other failures', () => {
    expect(checkInDownloadError('Storage limit reached')).toBeNull();
    expect(checkInDownloadError(null)).toBeNull();
  });
});
