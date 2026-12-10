<script lang="ts">
  import CrescentO from '$lib/brand/CrescentO.svelte';
  import { links, site } from '$lib/site.ts';

  const cols = [
    {
      title: 'Yorin',
      items: [
        { href: '/features', label: 'Features' },
        { href: '/download', label: 'Download' },
        { href: '/changelog', label: 'Changelog' },
        { href: '/#faq', label: 'FAQ' },
      ],
    },
    {
      title: 'Help',
      items: [
        { href: '/guides/suwayomi', label: 'Guides' },
        { href: '/privacy', label: 'Privacy' },
        { href: '/legal', label: 'Legal' },
        { href: '/credits', label: 'Credits' },
      ],
    },
    {
      title: 'Community',
      items: [
        { href: links.source, label: 'Source code on GitHub' },
        { href: links.issues, label: 'Report a problem' },
        { href: links.discord, label: 'Discord' },
      ],
    },
  ];
</script>

<footer>
  <div class="container">
    <div class="top">
      <div class="about">
        <CrescentO size={56} label="" />
        <strong>{site.tagline}</strong>
        <span class="jp"><span lang="ja">{site.kana}</span> · {site.pronunciation}</span>
      </div>
      {#each cols as col (col.title)}
        <nav aria-label={col.title}>
          <h2>{col.title}</h2>
          <ul>
            {#each col.items as item (item.href)}
              <li>
                <a href={item.href} rel={item.href.startsWith('http') ? 'noopener' : undefined}>
                  {item.label}
                </a>
              </li>
            {/each}
          </ul>
        </nav>
      {/each}
    </div>
    <div class="bottom">
      <span>
        Yorin ships no content. Screenshots on this site show public-domain and openly licensed works only
        (see <a href="/credits">Credits</a>). No cookies, no analytics.
      </span>
      <span>
        Open source. The Android app is based on Mihon (Apache-2.0). © {site.handle}
      </span>
    </div>
  </div>
</footer>

<style>
  footer {
    margin-top: var(--space-11);
    border-top: 1px solid var(--color-line);
    background: var(--color-bg);
    padding: 56px 0 calc(40px + env(safe-area-inset-bottom));
    font-size: 15px;
  }
  .top {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(180px, 1fr));
    gap: 32px;
  }
  .about {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  .about strong {
    font-size: 22px;
    font-weight: 650;
    letter-spacing: -0.02em;
  }
  .jp {
    color: var(--color-mut);
    font-family: var(--font-jp);
  }
  h2 {
    font-size: 15px;
    font-weight: 650;
    letter-spacing: 0;
    margin-bottom: 12px;
  }
  ul {
    list-style: none;
    display: grid;
    gap: 10px;
  }
  nav a {
    color: var(--color-mut);
    display: inline-block;
    padding: 2px 0;
    transition: color var(--dur-base);
  }
  nav a:hover {
    color: var(--color-text);
  }
  .bottom {
    display: flex;
    flex-wrap: wrap;
    justify-content: space-between;
    gap: 12px 32px;
    margin-top: 40px;
    border-top: 1px solid var(--color-line);
    padding-top: 24px;
    font-size: 14px;
    color: var(--color-mut);
  }
  .bottom a {
    text-decoration: underline;
    text-underline-offset: 3px;
  }
  .bottom > span {
    max-width: 64ch;
  }
</style>
