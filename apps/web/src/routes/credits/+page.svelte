<script lang="ts">
  import Seo from '$lib/components/Seo.svelte';
  import { credits } from '$lib/credits.ts';
  import contributorsFile from '../../../../../contracts/contributors.json';
  import {
    groupContributors,
    parseContributors,
    platformName,
  } from '../../../../desktop/src/lib/contributors/contributors.ts';

  // Built from the same file as the apps, at build time; the apps also refresh it at runtime, this page does not.
  const groups = groupContributors(parseContributors(contributorsFile) ?? []);
  const people = [
    { title: 'Code', list: groups.code },
    { title: 'Ideas and reports', list: groups.ideas },
  ].filter((g) => g.list.length);
</script>

<Seo
  title="Credits"
  path="/credits"
  description="The public-domain and Creative Commons works shown in Yorin's screenshots, with their authors and licences."
  image="/og-credits.png"
  imageAlt="Yorin credits card: the works shown in Yorin screenshots"
/>

<div class="container page">
  <header class="head">
    <p class="eyebrow">Credits</p>
    <h1>The works in our screenshots</h1>
    <p class="lede">
      Every screenshot on this site was taken in the real apps with works that are free to share: comics in
      the public domain, Pepper&amp;Carrot and the Blender open movies. Thank you to the artists who made them
      free.
    </p>
  </header>

  {#if people.length}
    <section class="group" aria-labelledby="people">
      <h2 id="people">People</h2>
      <p class="sub">
        The people who wrote code for Yorin or gave it an idea. Want to be listed? Send a pull request on
        GitHub, or an idea on Discord or Reddit.
      </p>
      {#each people as g (g.title)}
        <h3 class="ptitle">{g.title}</h3>
        <ul class="list people">
          {#each g.list as p (p.id)}
            <li class="card item person">
              <span class="av" aria-hidden="true">
                <span>{p.name.slice(0, 1).toUpperCase()}</span>
                {#if p.avatar}<img src={p.avatar} alt="" loading="lazy" referrerpolicy="no-referrer" />{/if}
              </span>
              <div class="pbody">
                {#if p.url}
                  <a class="title" href={p.url} rel="noopener">{p.name}</a>
                {:else}
                  <span class="title">{p.name}</span>
                {/if}
                <p class="by">{p.handle} · {platformName(p.platform)}</p>
                {#each p.contributions as c (c.text)}<p class="note">{c.text}</p>{/each}
              </div>
            </li>
          {/each}
        </ul>
      {/each}
    </section>
  {/if}

  {#each credits as g, i (g.group)}
    <section class="group" aria-labelledby="credits-{i}">
      <h2 id="credits-{i}">{g.group}</h2>
      <ul class="list">
        {#each g.items as c (c.title)}
          <li class="card item">
            <div class="top">
              <a class="title" href={c.url} rel="noopener">{c.title}</a>
              <span class="year">{c.year}</span>
            </div>
            <p class="by">{c.author}</p>
            <p class="lic">
              {#if c.licenceUrl}
                <a href={c.licenceUrl} rel="noopener license">{c.licence}</a>
              {:else}
                {c.licence}
              {/if}
            </p>
            {#if c.note}<p class="note">{c.note}</p>{/if}
          </li>
        {/each}
      </ul>
    </section>
  {/each}

  <p class="fine">
    Stills in the screenshots are the films’ own artwork, released with them under the same licences.
    Screenshots are cropped and resized; the works themselves are unchanged. Covers on Android come from the
    app’s Local source; film details and ratings are what the Cinemeta add-on returns. The Yorin apps ship
    none of these works.
  </p>
</div>

<style>
  .page {
    padding-top: clamp(32px, 6vw, 64px);
  }
  .head {
    max-width: 720px;
    margin-bottom: var(--space-9);
  }
  .head h1 {
    margin: var(--space-3) 0 var(--space-4);
    font-size: clamp(36px, 5vw, 52px);
    letter-spacing: -0.03em;
    line-height: 1.05;
  }
  .group + .group {
    margin-top: var(--space-9);
  }
  .group h2 {
    font-size: var(--text-title3);
    margin-bottom: var(--space-5);
  }
  .sub {
    max-width: 720px;
    margin-bottom: var(--space-5);
    color: var(--color-text-2);
    font-size: 14px;
  }
  .ptitle {
    margin: var(--space-5) 0 var(--space-3);
    font-size: 15px;
    color: var(--color-text-2);
  }
  .people {
    grid-template-columns: repeat(auto-fill, minmax(340px, 1fr));
  }
  .person {
    grid-template-columns: auto 1fr;
    align-items: center;
    gap: var(--space-4);
  }
  .person .note {
    margin-top: 0;
  }
  .av {
    position: relative;
    width: 44px;
    height: 44px;
    border-radius: 50%;
    overflow: hidden;
    display: grid;
    place-items: center;
    font-weight: 700;
    color: var(--color-accent-text);
    background: color-mix(in srgb, var(--color-accent-text) 16%, transparent);
  }
  .av img {
    position: absolute;
    inset: 0;
    width: 100%;
    height: 100%;
    object-fit: cover;
  }
  .list {
    list-style: none;
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(260px, 1fr));
    gap: var(--space-4);
  }
  .item {
    padding: var(--space-5) var(--space-6);
    display: grid;
    gap: var(--space-1);
    align-content: start;
  }
  .top {
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    gap: var(--space-3);
  }
  .title {
    font-weight: 600;
    font-size: 17px;
  }
  .title:hover {
    text-decoration: underline;
  }
  .year,
  .by,
  .note {
    color: var(--color-text-2);
    font-size: 14px;
  }
  .year {
    flex: none;
    color: var(--color-text-3);
  }
  .lic {
    font-size: 14px;
    font-weight: 600;
    color: var(--color-accent-text);
  }
  .lic a:hover {
    text-decoration: underline;
  }
  .note {
    margin-top: var(--space-2);
    color: var(--color-text-3);
  }
  .fine {
    margin-top: var(--space-9);
    max-width: 720px;
    font-size: 14px;
    color: var(--color-text-3);
  }
</style>
