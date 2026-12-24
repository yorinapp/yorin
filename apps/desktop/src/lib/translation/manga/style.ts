/** How the lettering looks, kept on this computer. Font and letter case are Settings › Translation. */
export type LetterStyle = {
  /** 1 fits each balloon; below and above shrinks and grows it. */
  size: number;
  /** A fixed size in points on a phone-wide page (14, 18 or 24); 0 follows the original lettering. */
  fixed: 0 | 14 | 18 | 24;
  /** `auto` takes the balloon's own ink. */
  ink: 'auto' | 'black' | 'white';
  /** `page` takes the page's own colours and outline; `plain` is black or white by the balloon's brightness. */
  colors: 'page' | 'plain';
  weight: 400 | 600 | 700;
  /** Hide the original until its translation is there. */
  blur: boolean;
};

const STYLE_KEY = 'yorin.translation.manga';
export const defaultStyle: LetterStyle = {
  size: 1,
  fixed: 0,
  ink: 'auto',
  colors: 'page',
  weight: 700,
  blur: true,
};

export function loadStyle(): LetterStyle {
  try {
    return {
      ...defaultStyle,
      ...(JSON.parse(localStorage.getItem(STYLE_KEY) ?? '{}') as Partial<LetterStyle>),
    };
  } catch {
    return { ...defaultStyle };
  }
}

/** Saves a change (read fresh, so the reader and Settings never overwrite each other) and returns the style. */
export function saveStyle(patch: Partial<LetterStyle>): LetterStyle {
  const style = { ...loadStyle(), ...patch };
  try {
    localStorage.setItem(STYLE_KEY, JSON.stringify(style));
  } catch {
    /* private mode: the style lasts this session */
  }
  return style;
}

/** Lettering fonts: the tiles in Settings. Any other name is a font family the reader typed. */
export const FONTS = [
  { id: '', name: 'Comic', stack: '"Comic Neue", "Comic Sans MS", "Chalkboard SE", system-ui, sans-serif' },
  { id: 'clean', name: 'Clean', stack: '"Inter", system-ui, -apple-system, "Segoe UI", sans-serif' },
  {
    id: 'narrow',
    name: 'Narrow',
    stack: '"Arial Narrow", "Roboto Condensed", "Liberation Sans Narrow", "Helvetica Neue", sans-serif',
  },
  { id: 'serif', name: 'Serif', stack: '"Georgia", "Times New Roman", "Noto Serif", serif' },
] as const;

export function fontStack(id: string): string {
  const known = FONTS.find((f) => f.id === id.trim());
  return known ? known.stack : `"${id.trim()}", ${FONTS[0].stack}`;
}
