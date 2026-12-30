<script lang="ts">
  import Contributors from './Contributors.svelte';
  import DiscordSettings from '$lib/discord/DiscordSettings.svelte';
  import TrackingSettings from '$lib/tracking/TrackingSettings.svelte';
  import AccountSettings from '$lib/account/AccountSettings.svelte';
  import AccountCard from '$lib/account/AccountCard.svelte';
  import DownloadSettings from '$lib/downloads/DownloadSettings.svelte';
  import CategorySettings from '$lib/manga/CategorySettings.svelte';
  import MediaCategorySettings from '$lib/media/MediaCategorySettings.svelte';
  import { categoryLayouts } from '$lib/library/layout';
  import LibraryUpdateSettings from '$lib/manga/LibraryUpdateSettings.svelte';
  import HabitSettings from '$lib/stats/HabitSettings.svelte';
  import NotificationSettings from '$lib/downloads/NotificationSettings.svelte';
  import SyncSettings from '$lib/downloads/SyncSettings.svelte';
  import SendToTV from '$lib/tv/SendToTV.svelte';
  import TorBoxSettings from '$lib/media/TorBoxSettings.svelte';
  import TorrentSettings from '$lib/media/TorrentSettings.svelte';
  import TranslationSettings from '$lib/translation/TranslationSettings.svelte';
  import YorinServerSettings from '$lib/yorinserver/YorinServerSettings.svelte';
  import { goto } from '$app/navigation';
  import { platform } from '$lib/platform';
  import CrescentO from '$lib/ds/brand/CrescentO.svelte';
  import Wordmark from '$lib/ds/brand/Wordmark.svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import Group from '$lib/ds/components/Group.svelte';
  import CustomizeSheet from '$lib/library/CustomizeSheet.svelte';
  import IconSquare from '$lib/ds/components/IconSquare.svelte';
  import Kbd from '$lib/ds/components/Kbd.svelte';
  import ListRow from '$lib/ds/components/ListRow.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import Segmented from '$lib/ds/components/Segmented.svelte';
  import Slider from '$lib/ds/components/Slider.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import { palettes } from '$lib/ds/tokens/palettes.ts';
  import { settingsPages, type SettingsPageId } from '$lib/commands';
  import { api } from '$lib/api';
  import { appInfo, type AppInfo } from '$lib/ipc';
  import { searchSettings } from './search';
  import { modes } from '$lib/nav';
  import { sourcePrefs } from '$lib/sources/prefs.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { updater } from '$lib/updater/updater.svelte';
  const nightlyLabel = typeof __YORIN_NIGHTLY__ === 'string' ? __YORIN_NIGHTLY__ : '';
  import { backupUi } from '$lib/manga/stores.svelte';
  import AudioOutputSettings from './AudioOutputSettings.svelte';
  import AudioSettings from './AudioSettings.svelte';
  import SubtitlePreview from '$lib/player/SubtitlePreview.svelte';
  import SubtitleStyleControls from '$lib/player/SubtitleStyleControls.svelte';
  import PaletteCard from './PaletteCard.svelte';
  import TitlePageEditor from '$lib/titlepage/TitlePageEditor.svelte';
  import { settings } from './settings.svelte';

  /** Settings as on iOS: grouped sections with coloured icons on the left, the section on the right. */
  let { section }: { section: SettingsPageId } = $props();
  let titlePagesOpen = $state(false);
  const current = $derived(settingsPages.find((p) => p.id === section)!);
  let editing = $state<'light' | 'dark'>(settings.scheme);
  let find = $state('');
  let info = $state<AppInfo | null>(null);
  let customizeOpen = $state(false);
  let customizePage = $state<'library' | 'home'>('library');
  const hits = $derived(find.trim() ? searchSettings(settingsPages, find) : []);

  $effect(() => {
    if (section === 'about' && !info) void appInfo().then((i) => (info = i));
  });

  const playbackRows = [
    ['autoplay', 'Autoplay the next episode', 'play'],
    ['skipFiller', 'Skip filler when autoplaying', 'forward'],
    ['incognito', 'Incognito (no progress or history)', 'eye-off'],
  ] as const;
  const skipRows = [
    ['autoSkipOpening', 'Openings'],
    ['autoSkipEnding', 'Endings'],
    ['autoSkipRecap', 'Recaps'],
  ] as const;

  const groups: SettingsPageId[][] = [
    ['general', 'appearance'],
    ['library', 'reader', 'habits', 'player', 'translation', 'server', 'tracking', 'discord'],
    ['downloads', 'notifications', 'sync'],
    ['keyboard', 'advanced', 'about'],
  ];

  const later: Partial<Record<SettingsPageId, { milestone: string; rows: [string, string][] }>> = {
    reader: {
      milestone: 'M1',
      rows: [
        ['Reading mode', 'Paged, right to left'],
        ['Page layout', 'Single'],
        ['Preload', '3 pages'],
      ],
    },
    advanced: {
      milestone: 'later',
      rows: [
        ['Network logs', 'Off'],
        ['Clear cover cache', '412 MB'],
        ['Reset onboarding', ''],
      ],
    },
  };

  sourcePrefs.load();
</script>

<div class="settings">
  <aside>
    <h1>Settings</h1>
    {#if !find.trim()}<AccountCard active={section === 'account'} />{/if}
    <SearchField bind:value={find} placeholder="Find a setting" />
    <nav aria-label="Settings sections">
      {#if find.trim()}
        <ul>
          {#each hits as h (h.id)}
            {@const p = settingsPages.find((x) => x.id === h.id)!}
            <li>
              <a
                href="/settings/{p.id}{h.anchor ? `#${h.anchor}` : ''}"
                class:active={p.id === section}
                aria-current={p.id === section ? 'page' : undefined}
              >
                <IconSquare icon={p.icon} color={p.color} size={28} />
                <span class="hit">
                  <span>{p.label}</span>
                  {#if h.match}<small>{h.match}</small>{/if}
                </span>
              </a>
            </li>
          {:else}
            <li class="none t-footnote t-3">No setting matches “{find.trim()}”</li>
          {/each}
        </ul>
      {:else}
        {#each groups as group, gi (gi)}
          <ul>
            {#each group as id (id)}
              {@const p = settingsPages.find((x) => x.id === id)!}
              <li>
                <a
                  href="/settings/{p.id}"
                  class:active={p.id === section}
                  aria-current={p.id === section ? 'page' : undefined}
                >
                  <IconSquare icon={p.icon} color={p.color} size={28} />
                  <span>{p.label}</span>
                </a>
              </li>
            {/each}
          </ul>
        {/each}
      {/if}
    </nav>
  </aside>

  <section class="detail">
    <h2 class="page-title">{current.label}</h2>

    {#if section === 'general'}
      <Group header="Modes" footer="Turning a mode off hides it everywhere. Your library stays.">
        {#each modes as m (m.id)}
          <ListRow title={m.label} icon={m.id} color="var(--mode-{m.id})">
            {#snippet trailing()}
              <Toggle
                label={m.label}
                checked={settings.value.enabledModes[m.id]}
                onchange={(v) => settings.set('enabledModes', { ...settings.value.enabledModes, [m.id]: v })}
              />
            {/snippet}
          </ListRow>
        {/each}
      </Group>
      <Group header="Language" footer="Only English ships until the strings settle (after M3).">
        <ListRow title="App language" icon="language" color="blue">
          {#snippet trailing()}
            <Segmented
              label="Language"
              size="sm"
              value={settings.value.language}
              onchange={(v) => settings.set('language', v)}
              options={[
                { value: 'system', label: 'System' },
                { value: 'en', label: 'English' },
              ]}
            />
          {/snippet}
        </ListRow>
      </Group>
      <Group header="Updates">
        <ListRow
          title="Check for updates automatically"
          subtitle="At launch and every 6 hours"
          icon="download"
          color="green"
        >
          {#snippet trailing()}<Toggle
              label="Check for updates"
              checked={settings.value.checkUpdates}
              onchange={(v) => settings.set('checkUpdates', v)}
            />{/snippet}
        </ListRow>
        <ListRow
          title="Install updates automatically"
          subtitle="Downloads in the background; the new version starts the next time you open Yorin"
          icon="refresh"
          color="green"
        >
          {#snippet trailing()}<Toggle
              label="Install updates automatically"
              checked={settings.value.autoUpdate}
              disabled={!settings.value.checkUpdates}
              onchange={(v) => settings.set('autoUpdate', v)}
            />{/snippet}
        </ListRow>
      </Group>
    {:else if section === 'appearance'}
      <Group header="Light and dark">
        <ListRow title="Theme" icon="monitor" color="indigo">
          {#snippet trailing()}
            <Segmented
              label="Theme"
              size="sm"
              value={settings.value.themeMode}
              onchange={(v) => settings.set('themeMode', v)}
              options={[
                { value: 'system', label: 'System', icon: 'monitor' },
                { value: 'light', label: 'Light', icon: 'sun' },
                { value: 'dark', label: 'Dark', icon: 'moon' },
              ]}
            />
          {/snippet}
        </ListRow>
        <ListRow title="Pure black in dark mode" subtitle="For OLED screens" icon="moon" color="gray">
          {#snippet trailing()}<Toggle
              label="Pure black"
              checked={settings.value.pureBlack}
              onchange={(v) => settings.set('pureBlack', v)}
            />{/snippet}
        </ListRow>
        {#if platform === 'windows' || platform === 'macos'}
          <ListRow
            title="Translucent sidebar"
            subtitle={platform === 'macos' ? 'Native vibrancy' : 'Mica on Windows 11'}
            icon="sidebar"
            color="cyan"
          >
            {#snippet trailing()}<Toggle
                label="Translucent sidebar"
                checked={settings.value.translucency}
                onchange={(v) => settings.set('translucency', v)}
              />{/snippet}
          </ListRow>
        {/if}
      </Group>

      <section class="palettes">
        <div class="ph">
          <h3>Theme</h3>
          <Segmented
            label="Editing"
            size="sm"
            bind:value={editing}
            options={[
              { value: 'light', label: 'Light', icon: 'sun' },
              { value: 'dark', label: 'Dark', icon: 'moon' },
            ]}
          />
        </div>
        <div class="pgrid">
          {#each palettes as def (def.id)}
            <PaletteCard
              {def}
              scheme={editing}
              black={editing === 'dark' && settings.value.pureBlack}
              selected={(editing === 'dark' ? settings.value.darkPalette : settings.value.lightPalette) ===
                def.id}
              onselect={() => settings.set(editing === 'dark' ? 'darkPalette' : 'lightPalette', def.id)}
            />
          {/each}
        </div>
        <p class="t-footnote t-2 pfoot">
          The twelve palettes from the phone apps, plus Moonlit / Night ring, the Yorin look. Light and dark
          can differ.
        </p>
      </section>

      <Group header="Text and layout">
        <ListRow title="Text size" icon="tag" color="orange">
          {#snippet trailing()}
            <div class="slider">
              <Slider
                label="Text size"
                min={0.9}
                max={1.3}
                step={0.05}
                value={settings.value.textScale}
                format={(v) => `${Math.round(v * 100)}%`}
                onchange={(v) => settings.set('textScale', v)}
              />
            </div>
          {/snippet}
        </ListRow>
        <ListRow title="Density" subtitle="Cover sizes in grids" icon="grid" color="teal">
          {#snippet trailing()}
            <Segmented
              label="Density"
              size="sm"
              value={settings.value.density}
              onchange={(v) => settings.set('density', v)}
              options={[
                { value: 'comfortable', label: 'Comfortable' },
                { value: 'cozy', label: 'Cozy' },
                { value: 'compact', label: 'Compact' },
              ]}
            />
          {/snippet}
        </ListRow>
      </Group>

      <Group
        header="Look and motion"
        footer="Motion: page transitions, lifts and sliding highlights. It stays calm whenever the system asks for reduced motion."
      >
        <ListRow
          title="Sections style"
          subtitle="Manga, Anime and Movies &amp; TV in the sidebar"
          icon="grid"
          color="pink"
        >
          {#snippet trailing()}
            <Segmented
              label="Sections style"
              size="sm"
              value={settings.value.sectionsStyle}
              onchange={(v) => settings.set('sectionsStyle', v)}
              options={[
                { value: 'flat', label: 'Flat' },
                { value: 'tiles', label: 'Tiles' },
              ]}
            />
          {/snippet}
        </ListRow>
        <ListRow
          title="Sections layout"
          subtitle="Manga, Anime and Movies & TV in the sidebar"
          icon="sidebar"
          color="blue"
        >
          {#snippet trailing()}
            <Segmented
              label="Sections layout"
              size="sm"
              value={settings.value.sectionsLayout}
              onchange={(v) => settings.set('sectionsLayout', v)}
              options={[
                { value: 'horizontal', label: 'Horizontal' },
                { value: 'vertical', label: 'Vertical' },
              ]}
            />
          {/snippet}
        </ListRow>
        <ListRow title="Section counts" subtitle="How many titles each library has" icon="list" color="blue">
          {#snippet trailing()}
            <Segmented
              label="Section counts"
              size="sm"
              value={settings.value.sectionCounts}
              onchange={(v) => settings.set('sectionCounts', v)}
              options={[
                { value: 'auto', label: 'Vertical only' },
                { value: 'always', label: 'Always' },
                { value: 'never', label: 'Never' },
              ]}
            />
          {/snippet}
        </ListRow>
        <ListRow title="Motion" subtitle="Fluid transitions and hover effects" icon="sparkles" color="purple">
          {#snippet trailing()}<Toggle
              label="Motion"
              checked={settings.value.motion}
              onchange={(v) => settings.set('motion', v)}
            />{/snippet}
        </ListRow>
        <ListRow
          title="Blur behind panels"
          subtitle="Frosted glass on the top bar and over artwork"
          icon="layers"
          color="cyan"
        >
          {#snippet trailing()}<Toggle
              label="Blur behind panels"
              checked={settings.value.blur}
              onchange={(v) => settings.set('blur', v)}
            />{/snippet}
        </ListRow>
        <ListRow
          title="Logo in the sidebar"
          subtitle="Yorin and 夜輪 above the sections"
          icon="moon"
          color="indigo"
        >
          {#snippet trailing()}<Toggle
              label="Logo in the sidebar"
              checked={settings.value.sidebarLogo}
              onchange={(v) => settings.set('sidebarLogo', v)}
            />{/snippet}
        </ListRow>
        <ListRow title="Backdrop blur" subtitle="Background art on title pages" icon="eye-off" color="gray">
          {#snippet trailing()}
            <div class="slider">
              <Slider
                label="Backdrop blur"
                min={0}
                max={40}
                step={2}
                value={settings.value.backdropBlur}
                format={(v) => (v === 0 ? 'Off' : `${v}`)}
                onchange={(v) => settings.set('backdropBlur', v)}
              />
            </div>
          {/snippet}
        </ListRow>
      </Group>

      <Group
        header="Fine-tuning"
        footer="Small touches to make Yorin feel like yours. They sync and go into backups with your other settings."
      >
        <ListRow title="Corners" subtitle="Cards, covers and buttons" icon="square" color="orange">
          {#snippet trailing()}
            <Segmented
              label="Corners"
              size="sm"
              value={settings.value.corners}
              onchange={(v) => settings.set('corners', v)}
              options={[
                { value: 'square', label: 'Square' },
                { value: 'default', label: 'Default' },
                { value: 'round', label: 'Round' },
              ]}
            />
          {/snippet}
        </ListRow>
        <ListRow
          title="Accent glow"
          subtitle="Under hovered covers and the active section"
          icon="sparkles"
          color="pink"
        >
          {#snippet trailing()}
            <Segmented
              label="Accent glow"
              size="sm"
              value={settings.value.glow}
              onchange={(v) => settings.set('glow', v)}
              options={[
                { value: 'off', label: 'Off' },
                { value: 'subtle', label: 'Subtle' },
                { value: 'strong', label: 'Strong' },
              ]}
            />
          {/snippet}
        </ListRow>
        <ListRow title="Animation speed" subtitle="Transitions and hovers" icon="gauge" color="purple">
          {#snippet trailing()}
            <Segmented
              label="Animation speed"
              size="sm"
              value={settings.value.animSpeed}
              onchange={(v) => settings.set('animSpeed', v)}
              options={[
                { value: 'relaxed', label: 'Relaxed' },
                { value: 'normal', label: 'Normal' },
                { value: 'snappy', label: 'Snappy' },
              ]}
            />
          {/snippet}
        </ListRow>
        <ListRow title="Cover hover" subtitle="When you point at a cover" icon="grid" color="teal">
          {#snippet trailing()}
            <Segmented
              label="Cover hover"
              size="sm"
              value={settings.value.coverHover}
              onchange={(v) => settings.set('coverHover', v)}
              options={[
                { value: 'lift', label: 'Lift' },
                { value: 'still', label: 'Still' },
              ]}
            />
          {/snippet}
        </ListRow>
        <ListRow title="Glass" subtitle="How see-through the frosted panels are" icon="layers" color="cyan">
          {#snippet trailing()}
            <Segmented
              label="Glass"
              size="sm"
              value={settings.value.glass}
              onchange={(v) => settings.set('glass', v)}
              options={[
                { value: 'clear', label: 'Clear' },
                { value: 'default', label: 'Default' },
                { value: 'solid', label: 'Solid' },
              ]}
            />
          {/snippet}
        </ListRow>
        <ListRow title="Font" subtitle="The interface font" icon="tag" color="indigo">
          {#snippet trailing()}
            <Segmented
              label="Font"
              size="sm"
              value={settings.value.uiFont}
              onchange={(v) => settings.set('uiFont', v)}
              options={[
                { value: 'outfit', label: 'Yorin' },
                { value: 'system', label: 'System' },
              ]}
            />
          {/snippet}
        </ListRow>
      </Group>
      <Group
        header="Title pages"
        footer="The button bar, Share and ⋯ at the top right, the ⋯ menu and the second title, for each kind of page."
      >
        <ListRow
          title="Customize title pages"
          subtitle="Bar style, icon colour, buttons and the ⋯ menu"
          icon="sliders"
          color="purple"
          chevron
          onclick={() => (titlePagesOpen = true)}
        />
      </Group>
      <TitlePageEditor bind:open={titlePagesOpen} />
    {:else if section === 'habits'}
      <HabitSettings />
    {:else if section === 'translation'}
      <TranslationSettings />
    {:else if section === 'server'}
      <YorinServerSettings />
    {:else if section === 'tracking'}
      <TrackingSettings />
    {:else if section === 'discord'}
      <DiscordSettings />
    {:else if section === 'downloads'}
      <DownloadSettings />
    {:else if section === 'notifications'}
      <NotificationSettings />
    {:else if section === 'account'}
      <AccountSettings />
    {:else if section === 'sync'}
      <Group
        header="Backup"
        footer="Backups are .tachibk files, the same format as Yorin on your phone, Mihon and Aniyomi. A Paperback backup (.pas4) restores too. You can also drop one on the window."
      >
        <ListRow
          title="Restore from backup…"
          subtitle="Bring a library over from another device, Mihon, Aniyomi or Paperback"
          icon="upload"
          color="blue"
        >
          {#snippet trailing()}
            <Button size="sm" variant="secondary" onclick={() => backupUi.openRestore()}>Choose file…</Button>
          {/snippet}
        </ListRow>
        <ListRow title="Create backup…" subtitle="Save your library to a file" icon="archive" color="cyan">
          {#snippet trailing()}
            <Button size="sm" variant="secondary" onclick={() => backupUi.openCreate()}>Create…</Button>
          {/snippet}
        </ListRow>
      </Group>
      <SendToTV />
      <SyncSettings />
    {:else if section === 'keyboard'}
      <Group header="Shortcuts" footer="Remapping arrives later; every shortcut will be editable here.">
        {#each [['Search or jump to', 'Mod+K'], ['Home … Downloads', 'Mod+1'], ['Switch mode', 'Alt+1'], ['Settings', 'Mod+,'], ['Toggle sidebar', 'Mod+\\'], ['Light / dark', 'Shift+Mod+L'], ['All shortcuts', 'Shift+Mod+/']] as [label, combo] (label)}
          <ListRow title={label!}>{#snippet trailing()}<Kbd combo={combo!} />{/snippet}</ListRow>
        {/each}
      </Group>
    {:else if section === 'about'}
      <div class="about">
        <CrescentO size={96} glow />
        <div class="wm"><Wordmark height={30} /></div>
        <p class="t-2">Your nights, in one ring.</p>
        <p class="t-footnote t-3 tabular">
          Version {info?.version ?? '…'} · {info?.os ?? ''}
          {info?.arch ?? ''}{info?.debug ? ' · debug' : ''}
        </p>
        {#if nightlyLabel}
          <p class="t-footnote t-3 tabular">Nightly {nightlyLabel}</p>
        {/if}
      </div>
      <Group header="Updates">
        <ListRow
          title="Software update"
          subtitle={updater.state.kind === 'available'
            ? `Yorin ${updater.state.version} is available`
            : updater.state.kind === 'current'
              ? 'Yorin is up to date'
              : updater.state.kind === 'error'
                ? 'Last check failed'
                : 'Checks at launch and every 6 hours'}
          icon="download"
          color="green"
        >
          {#snippet trailing()}
            <Button
              size="sm"
              variant={updater.state.kind === 'available' ? 'primary' : 'secondary'}
              loading={updater.state.kind === 'checking'}
              onclick={() => {
                ui.updateOpen = true;
                if (updater.state.kind !== 'available') void updater.check();
              }}
            >
              {updater.state.kind === 'available' ? 'Update' : 'Check now'}
            </Button>
          {/snippet}
        </ListRow>
        <ListRow
          title="Channel"
          subtitle="Test builds come from the test release"
          icon="layers"
          color="indigo"
        >
          {#snippet trailing()}
            <Segmented
              label="Update channel"
              size="sm"
              value={settings.value.updateChannel}
              onchange={(v) => settings.set('updateChannel', v)}
              options={[
                { value: 'stable', label: 'Stable' },
                { value: 'beta', label: 'Beta' },
                { value: 'test', label: 'Test' },
              ]}
            />
          {/snippet}
        </ListRow>
        <ListRow
          title="What's new"
          icon="sparkles"
          color="pink"
          chevron
          onclick={() => (ui.whatsNewOpen = true)}
        />
        <ListRow
          title="Welcome screens"
          subtitle="See the first-run tour again"
          icon="rocket"
          color="orange"
          chevron
          onclick={() => goto('/welcome')}
        />
      </Group>
      <Group header="Community">
        {#if nightlyLabel}
          <ListRow
            title="Report a nightly bug"
            subtitle="Opens the Discord beta channel"
            icon="bug"
            color="orange"
            chevron
            onclick={() => void api.openExternal('https://discord.gg/T8rUAeHfu2')}
          />
        {/if}
        <ListRow
          title="Discord"
          subtitle="Chat, help and news"
          icon="users"
          color="indigo"
          chevron
          onclick={() => void api.openExternal('https://discord.gg/T8rUAeHfu2')}
        />
        <ListRow
          title="GitHub"
          subtitle="Releases and source"
          icon="external"
          color="gray"
          chevron
          onclick={() => void api.openExternal('https://github.com/yorinapp/yorin')}
        />
      </Group>
      <Contributors />
      <Group
        header="Legal"
        footer="Yorin bundles Outfit and Zen Kaku Gothic New (SIL OFL 1.1) and Lucide icons (ISC). Provider logos are from Simple Icons (CC0); trademarks belong to their owners. The full list is in THIRD_PARTY.md."
      >
        <ListRow
          title="Acknowledgements"
          icon="info"
          color="gray"
          chevron
          onclick={() =>
            ui.toast({
              title: 'Acknowledgements',
              detail:
                'Fonts: OFL 1.1 · Icons: ISC · Provider logos: Simple Icons, CC0 · Tauri, Svelte: MIT/Apache-2.0',
            })}
        />
        <ListRow
          title="Reset all settings"
          icon="retry"
          color="red"
          onclick={() => {
            settings.reset();
            settings.set('onboarded', true);
            ui.toast({ title: 'Settings reset', tone: 'success' });
          }}
        />
      </Group>
    {:else if section === 'player'}
      <Group header="Playback" footer="Autoplay and its countdown apply to episodes only, never to movies.">
        {#each playbackRows as [key, title, icon] (key)}
          <ListRow {title} {icon} color="pink">
            {#snippet trailing()}<Toggle
                label={title}
                checked={settings.value.player[key]}
                onchange={(v) => settings.set('player', { ...settings.value.player, [key]: v })}
              />{/snippet}
          </ListRow>
        {/each}
      </Group>
      <AudioOutputSettings />
      <Group
        header="Skip automatically"
        footer="AniSkip and the source's own markers. The Skip pill shows either way."
      >
        {#each skipRows as [key, title] (key)}
          <ListRow {title} icon="forward" color="purple">
            {#snippet trailing()}<Toggle
                label={title}
                checked={settings.value.player[key]}
                onchange={(v) => settings.set('player', { ...settings.value.player, [key]: v })}
              />{/snippet}
          </ListRow>
        {/each}
      </Group>
      <Group
        header="Subtitle style"
        footer="Both players use it: drawn over the video for web playback, mpv's own renderer otherwise. The delay is set per playback in Audio & Subtitles."
      >
        <div class="subtitle-style">
          <SubtitlePreview style={settings.value.player.subtitles} />
          <SubtitleStyleControls
            style={settings.value.player.subtitles}
            onchange={(next) => settings.set('player', { ...settings.value.player, subtitles: next })}
          />
        </div>
      </Group>
      <AudioSettings />
      <TorrentSettings />
      <TorBoxSettings />
    {:else}
      {#if section === 'library'}
        <!-- The one switch on every platform (docs/english-titles.md): the library, title pages, history, updates,
             downloads, notifications, the reader and player, and AniList's cards. -->
        <Group
          header="Titles"
          footer="Anime and manga show their English name when AniList or MyAnimeList has one."
        >
          <ListRow title="English titles" icon="language" color="indigo">
            {#snippet trailing()}<Toggle
                label="English titles"
                checked={settings.value.englishTitles}
                onchange={(v) => settings.set('englishTitles', v)}
              />{/snippet}
          </ListRow>
        </Group>
        <Group
          header="Suggestions"
          footer="Under a title: titles like it from its own source, and community recommendations from AniList, MangaUpdates and MyAnimeList (public, no login). A row that is off is not shown or loaded. Only on this computer."
        >
          <ListRow title="Suggestions" icon="sparkles" color="purple">
            {#snippet trailing()}<Toggle
                label="Suggestions"
                checked={settings.value.suggestions.enabled}
                onchange={(v) => settings.set('suggestions', { ...settings.value.suggestions, enabled: v })}
              />{/snippet}
          </ListRow>
          <ListRow
            title="From the source"
            subtitle="Similar titles on the title's own source"
            icon="layers"
            color="blue"
          >
            {#snippet trailing()}<Toggle
                label="From the source"
                checked={settings.value.suggestions.fromSource}
                disabled={!settings.value.suggestions.enabled}
                onchange={(v) =>
                  settings.set('suggestions', { ...settings.value.suggestions, fromSource: v })}
              />{/snippet}
          </ListRow>
          <ListRow
            title="Recommended"
            subtitle="AniList, MangaUpdates and MyAnimeList"
            icon="star"
            color="orange"
          >
            {#snippet trailing()}<Toggle
                label="Recommended"
                checked={settings.value.suggestions.recommended}
                disabled={!settings.value.suggestions.enabled}
                onchange={(v) =>
                  settings.set('suggestions', { ...settings.value.suggestions, recommended: v })}
              />{/snippet}
          </ListRow>
        </Group>
        <Group
          header="Category layout"
          footer="Tabs: a row of tabs. Sections: every category one under the other, each one folds. Title only: just the category's name, with ← → or a two-finger swipe to switch. For all three libraries."
        >
          <ListRow title="Category layout" icon="layers" color="blue">
            {#snippet trailing()}<Segmented
                label="Category layout"
                size="sm"
                value={settings.value.categoryLayout}
                onchange={(v) => settings.set('categoryLayout', v)}
                options={categoryLayouts}
              />{/snippet}
          </ListRow>
        </Group>
        <Group
          header="Layout"
          footer="Which quick filters, Library panels and Home rows show, and their order. Travels with backups and folder sync to your other computers."
        >
          <ListRow
            title="Customize the library"
            subtitle="Quick filters and panels"
            icon="wand"
            color="purple"
            chevron
            onclick={() => {
              customizePage = 'library';
              customizeOpen = true;
            }}
          />
          <ListRow
            title="Customize Home"
            subtitle="Rows and their order"
            icon="home"
            color="blue"
            chevron
            onclick={() => {
              customizePage = 'home';
              customizeOpen = true;
            }}
          />
        </Group>
        <CustomizeSheet
          bind:open={customizeOpen}
          bind:page={customizePage}
          library={settings.value.mode === 'novels' ? 'manga' : settings.value.mode}
        />
        <CategorySettings />
        {#if settings.value.enabledModes.anime}<MediaCategorySettings section="anime" />{/if}
        {#if settings.value.enabledModes.movies}<MediaCategorySettings section="movies" />{/if}
        <LibraryUpdateSettings />
        <Group
          header="Sources"
          footer="Repositories, installed sources and add-ons for every library: add, update or remove them."
        >
          <ListRow title="Manage sources" icon="puzzle" color="purple" href="/sources" chevron />
        </Group>
        <Group
          header="Global search"
          footer="Search asks every installed manga source, or only the ones you pinned on the Sources page."
        >
          <ListRow title="Only search pinned sources" icon="pin" color="blue">
            {#snippet trailing()}
              <Toggle
                label="Only search pinned sources"
                checked={sourcePrefs.onlySearchPinned}
                onchange={(v) => sourcePrefs.setOnlySearchPinned(v)}
              />
            {/snippet}
          </ListRow>
        </Group>
      {/if}
      {@const l = later[section]}
      {#if l}
        <Group
          header={current.label}
          footer="Arrives in {l.milestone}. Shown here so the layout can be judged."
        >
          {#each l.rows as [title, value] (title)}
            <ListRow {title} chevron>{#snippet trailing()}<span>{value}</span>{/snippet}</ListRow>
          {/each}
        </Group>
      {/if}
    {/if}
  </section>
</div>

<style>
  .subtitle-style {
    display: grid;
    gap: 18px;
    max-width: 560px;
    padding: 16px;
  }
  .settings {
    display: grid;
    grid-template-columns: 290px 1fr;
    min-height: 100vh;
    background: radial-gradient(
      900px 360px at 85% -5%,
      color-mix(in srgb, var(--mode-accent, var(--color-primary)) 12%, transparent),
      transparent 65%
    );
  }
  aside {
    position: sticky;
    top: 0;
    align-self: start;
    height: 100vh;
    overflow-y: auto;
    display: flex;
    flex-direction: column;
    gap: 12px;
    padding: calc(var(--layout-titlebar) + 24px) 16px 24px var(--page-x);
  }
  aside h1 {
    margin: 0 0 2px;
    font-size: 34px;
    font-weight: 900;
    line-height: 1;
    letter-spacing: -0.02em;
  }
  nav {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  ul {
    list-style: none;
    margin: 0;
    padding: 0;
    display: flex;
    flex-direction: column;
    gap: 1px;
  }
  nav a {
    display: flex;
    align-items: center;
    gap: 12px;
    height: 42px;
    padding: 0 10px 0 7px;
    border-radius: 12px;
    color: var(--color-text-2);
    font-size: 14px;
    font-weight: 600;
    transition:
      background var(--dur-fast),
      color var(--dur-fast);
  }
  nav a :global(.sq) {
    transition: transform var(--dur-lift) var(--ease-lift);
  }
  nav a:hover {
    background: var(--color-hover);
    color: var(--color-text);
  }
  nav a:hover :global(.sq) {
    transform: rotate(-6deg) scale(1.06);
  }
  nav a.active {
    background: var(--color-fill-2);
    color: var(--color-text);
  }
  .detail {
    padding: calc(var(--layout-titlebar) + 24px) var(--page-x) 64px;
    max-width: 900px;
    width: 100%;
    display: flex;
    flex-direction: column;
    gap: 26px;
    animation: yorin-fade-up var(--dur-page) var(--ease-out);
  }
  .page-title {
    margin: 4px 0 0;
    font-size: 26px;
    font-weight: 800;
    letter-spacing: -0.01em;
  }
  .palettes {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  .ph {
    display: flex;
    justify-content: space-between;
    align-items: center;
    padding-left: 4px;
  }
  .ph h3 {
    margin: 0;
    font-size: 15px;
    font-weight: 700;
    color: var(--color-text-2);
  }
  .pgrid {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(140px, 1fr));
    gap: 18px 14px;
    padding: 18px;
    border-radius: var(--radius-lg);
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
  }
  .pfoot {
    padding-left: 4px;
  }
  .slider {
    width: 220px;
  }
  .about {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 8px;
    padding: 12px 0 4px;
    text-align: center;
  }
  .wm {
    color: var(--color-text);
    margin-top: 10px;
  }
  @media (max-width: 1100px) {
    .settings {
      grid-template-columns: 220px 1fr;
    }
  }
  .hit {
    display: flex;
    flex-direction: column;
    line-height: 1.2;
  }
  .hit small {
    font-size: 12px;
    color: var(--color-text-3);
  }
  .none {
    padding: 8px 10px;
  }
</style>
