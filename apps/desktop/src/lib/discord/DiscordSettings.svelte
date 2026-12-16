<script lang="ts">
  import { listen } from '@tauri-apps/api/event';
  import Group from '$lib/ds/components/Group.svelte';
  import ListRow from '$lib/ds/components/ListRow.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import { downloads } from '$lib/downloads/store.svelte';
  import { commands, type DiscordStatus } from '$lib/ipc/bindings';
  import { credit, platformName } from '$lib/contributors/contributors';
  import { contributors } from '$lib/contributors/store.svelte';
  import { api } from '$lib/api';
  import { isTauri } from '$lib/platform';

  /**
   * Settings › Discord (docs/discord-presence.md): show what you watch or read on your Discord profile. Off by
   * default, per device; needs no Yorin account and no Discord login (the local Discord app is asked).
   */
  const thanks = $derived(credit('discord-presence', contributors.people));
  const d = $derived(downloads.prefs.discord);
  $effect(() => downloads.start());

  let status = $state<DiscordStatus>('off');
  $effect(() => {
    if (!isTauri) return;
    const read = () => void commands.discordStatus().then((s) => (status = s));
    read();
    const off = listen('discord-status', read);
    return () => void off.then((f) => f());
  });

  const line = $derived(
    !d.enabled
      ? 'Off. Shows what you watch or read on your profile.'
      : status === 'connected'
        ? 'Connected to Discord'
        : "Discord isn't running",
  );

  const privacy = [
    ['showTitles', 'Show titles', 'Off: "Watching anime" or "Reading manga" with the Yorin logo', 'eye'],
    ['showCovers', 'Show covers', 'AniList and TMDB covers only, never a source', 'library'],
    ['anilistButton', 'View on AniList button', 'On titles with an AniList page', 'link'],
    ['hideAdult', 'Hide 18+ titles', 'Titles from adult sources send nothing', 'eye-off'],
  ] as const;
  const share = [
    ['shareVideo', 'Anime and video', 'Episodes, movies and shows', 'play'],
    ['shareManga', 'Manga', 'The chapter and page you are on', 'manga'],
    ['shareBooks', 'Books', 'Novels and books', 'book'],
  ] as const;
</script>

<Group
  header="Discord"
  footer="Yorin asks the Discord app on this computer to show it. Incognito and Friends never show, and the source, add-on or file name is never sent."
>
  <ListRow title="Show on Discord" subtitle={line} icon="users" color="indigo">
    {#snippet trailing()}<Toggle
        label="Show on Discord"
        checked={d.enabled}
        onchange={(v) => downloads.setPrefs((x) => (x.discord.enabled = v))}
      />{/snippet}
  </ListRow>
</Group>

<Group header="Privacy">
  {#each privacy as [key, title, subtitle, icon] (key)}
    <ListRow {title} {subtitle} {icon} color="gray">
      {#snippet trailing()}<Toggle
          label={title}
          checked={d[key]}
          onchange={(v) => downloads.setPrefs((x) => (x.discord[key] = v))}
        />{/snippet}
    </ListRow>
  {/each}
</Group>

<Group header="Share">
  {#each share as [key, title, subtitle, icon] (key)}
    <ListRow {title} {subtitle} {icon} color="gray">
      {#snippet trailing()}<Toggle
          label={title}
          checked={d[key]}
          onchange={(v) => downloads.setPrefs((x) => (x.discord[key] = v))}
        />{/snippet}
    </ListRow>
  {/each}
</Group>

{#if thanks}
  <p class="thanks t-footnote t-3">
    Suggested by
    {#if thanks.url}
      <a
        href={thanks.url}
        onclick={(e) => {
          e.preventDefault();
          void api.openExternal(thanks.url!);
        }}
      >
        {thanks.name}
      </a>
    {:else}{thanks.name}{/if}
    on {platformName(thanks.platform)}. Thank you.
  </p>
{/if}

<style>
  .thanks {
    padding: 0 4px;
  }
  .thanks a {
    color: var(--color-accent-text);
  }
  .thanks a:hover {
    text-decoration: underline;
  }
</style>
