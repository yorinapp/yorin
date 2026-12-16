/** "last import today, 2:20 PM" / "last import 3 Dec, 2:20 PM" for the signed-in row. */
export function lastImportLine(at: number | null | undefined, now: Date = new Date()): string | null {
  if (!at) return null;
  const date = new Date(at);
  const time = date.toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' });
  const today = date.toDateString() === now.toDateString();
  const day = today ? 'today' : date.toLocaleDateString(undefined, { day: 'numeric', month: 'short' });
  return `last import ${day}, ${time}`;
}

/** The row's one-line state: the email and when it last ran. */
export function accountLine(
  email: string | null | undefined,
  at: number | null | undefined,
  now = new Date(),
) {
  return [email || 'Signed in', lastImportLine(at, now)].filter(Boolean).join(' · ');
}

export const number = (n: number) => n.toLocaleString('en-US');
