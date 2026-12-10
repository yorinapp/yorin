// See https://svelte.dev/docs/kit/types#app.d.ts
declare global {
  /** The nightly's build label (vite `define`), empty in the regular app. */
  const __YORIN_NIGHTLY__: string;

  namespace App {
    // interface Error {}
    // interface Locals {}
    // interface PageData {}
    // interface PageState {}
    // interface Platform {}
  }
}

export {};
