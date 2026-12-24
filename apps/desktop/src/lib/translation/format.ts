/** "212 MB", "21 MB", "850 KB". */
export function size(bytes: number): string {
  if (bytes >= 1024 * 1024 * 1024) return `${(bytes / 1024 ** 3).toFixed(1)} GB`;
  if (bytes >= 1024 * 1024) return `${Math.round(bytes / 1024 / 1024)} MB`;
  if (bytes >= 1024) return `${Math.round(bytes / 1024)} KB`;
  return bytes > 0 ? `${bytes} B` : '0 KB';
}

/** mm:ss or h:mm:ss, for "Translated up to 12:40". */
export function clock(seconds: number): string {
  const s = Math.max(0, Math.floor(seconds));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const r = s % 60;
  const mm = h > 0 ? String(m).padStart(2, '0') : String(m);
  return `${h > 0 ? `${h}:` : ''}${mm}:${String(r).padStart(2, '0')}`;
}

/** What an engine error says to the user, and what to try (the other modes). */
export function failureText(code: string, message: string): string {
  switch (code) {
    case 'rateLimited':
      return 'The service is busy. Try again in a moment, or use On device or your own AI key.';
    case 'unauthorized':
      return `The key was refused. ${message}`;
    case 'noKey':
    case 'noModel':
      return message;
    case 'network':
      return `Couldn't reach the translator (${message}).`;
    default:
      return message;
  }
}
