<script lang="ts">
  import '../app.css';
  import { onMount } from 'svelte';
  import { page } from '$app/state';
  import Wordmark from '$ds/brand/Wordmark.svelte';
  import Button from '$ds/components/Button.svelte';
  import TextField from '$ds/components/TextField.svelte';
  import { applyTheme } from '$ds/tokens/theme';
  import { api, whenSignedOut } from '$lib/api';

  let { children } = $props();

  const dark = window.matchMedia('(prefers-color-scheme: dark)');
  function theme() {
    applyTheme(document.documentElement, 'yorin', dark.matches ? 'dark' : 'light', false);
  }
  theme();
  onMount(() => {
    dark.addEventListener('change', theme);
    return () => dark.removeEventListener('change', theme);
  });

  let session = $state<{ passwordSet: boolean; signedIn: boolean } | null>(null);
  let password = $state('');
  let error = $state('');
  let busy = $state(false);
  whenSignedOut(() => session && (session.signedIn = false));

  async function check() {
    error = '';
    try {
      session = await api.me();
    } catch (e) {
      error = (e as Error).message;
    }
  }
  void check();

  async function signIn(event: SubmitEvent) {
    event.preventDefault();
    busy = true;
    error = '';
    try {
      await api.login(password);
      password = '';
      await check();
    } catch (e) {
      error = (e as Error).message;
    } finally {
      busy = false;
    }
  }

  async function signOut() {
    await api.logout();
    await check();
  }
</script>

{#if !session}
  {#if error}<main class="page"><p class="error">{error}</p></main>{/if}
{:else if !session.signedIn}
  <main class="login">
    <form onsubmit={signIn}>
      <Wordmark height={34} />
      <TextField label="Password" type="password" autocomplete="current-password" bind:value={password} />
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      <Button type="submit" variant="mode" full loading={busy}>Sign in</Button>
    </form>
  </main>
{:else}
  <header>
    <a class="brand" href="/" aria-label="Yorin Web, home"><Wordmark height={22} /></a>
    <nav>
      <a href="/" class:on={page.url.pathname === '/'}>Browse</a>
      <a href="/sources" class:on={page.url.pathname === '/sources'}>Sources</a>
      {#if session.passwordSet}<button type="button" onclick={signOut}>Sign out</button>{/if}
    </nav>
  </header>
  {@render children()}
{/if}

<style>
  header {
    position: sticky;
    top: 0;
    z-index: 20;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: var(--space-4);
    height: var(--layout-titlebar);
    padding: env(safe-area-inset-top) var(--page-x) 0;
    background: var(--glass-bg);
    backdrop-filter: var(--glass-blur);
    -webkit-backdrop-filter: var(--glass-blur);
    border-bottom: 1px solid var(--glass-edge);
  }
  nav {
    display: flex;
    gap: var(--space-1);
  }
  nav a,
  nav button {
    padding: 6px 12px;
    border: none;
    border-radius: var(--radius-pill);
    background: none;
    font-size: var(--text-footnote);
    font-weight: 600;
    color: var(--color-text-2);
  }
  nav a.on {
    background: var(--color-fill);
    color: var(--color-text);
  }
  .login {
    display: grid;
    place-items: center;
    min-height: 100dvh;
    padding: var(--space-5);
  }
  .login form {
    display: flex;
    flex-direction: column;
    gap: var(--space-4);
    width: min(320px, 100%);
  }
</style>
