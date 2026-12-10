<script lang="ts" module>
  // A small seeded generator, so the sky is the same on every build and on the server and the client.
  function rng(seed: number) {
    let s = seed;
    return () => {
      s = (s * 16807) % 2147483647;
      return s / 2147483647;
    };
  }
  const W = 1600;
  const H = 1000;
  const make = (seed: number, n: number, rMin: number, rMax: number) => {
    const r = rng(seed);
    return Array.from({ length: n }, () => ({
      x: Math.round(r() * W),
      y: Math.round(r() * H * 0.96),
      r: +(rMin + r() * (rMax - rMin)).toFixed(2),
    }));
  };
  const dust = make(11, 70, 0.5, 1.1);
  const mid = make(23, 36, 0.9, 1.5);
  const bright = make(37, 14, 1.4, 2.1);
  const sparks = [
    { x: 1110, y: 120, s: 9 },
    { x: 1490, y: 470, s: 8 },
    { x: 200, y: 640, s: 7 },
    { x: 760, y: 70, s: 6 },
    { x: 1300, y: 760, s: 7 },
  ];
  const spark = (x: number, y: number, s: number) =>
    `M${x} ${y - s}C${x + 0.18 * s} ${y - 0.18 * s} ${x + 0.18 * s} ${y - 0.18 * s} ${x + s} ${y}C${x + 0.18 * s} ${y + 0.18 * s} ${x + 0.18 * s} ${y + 0.18 * s} ${x} ${y + s}C${x - 0.18 * s} ${y + 0.18 * s} ${x - 0.18 * s} ${y + 0.18 * s} ${x - s} ${y}C${x - 0.18 * s} ${y - 0.18 * s} ${x - 0.18 * s} ${y - 0.18 * s} ${x} ${y - s}Z`;

  // Outline objects on a 100×100 grid, one stroke weight: the same family as the type icons and the Discord banner.
  const art = {
    openBook:
      '<path d="M50 28C40 20 22 18 8 20v52c14-2 32 0 42 8 10-8 28-10 42-8V20C78 18 60 20 50 28zM50 28v52M16 34c8-1 16 0 28 5M16 46c8-1 16 0 28 5M84 34c-8-1-16 0-28 5M84 46c-8-1-16 0-28 5"/>',
    film: '<rect x="4" y="28" width="92" height="44" rx="5"/><path d="M12 32h4v5h-4zM28 32h4v5h-4zM44 32h4v5h-4zM60 32h4v5h-4zM76 32h4v5h-4zM12 63h4v5h-4zM28 63h4v5h-4zM44 63h4v5h-4zM60 63h4v5h-4zM76 63h4v5h-4z"/><rect x="10" y="41" width="24" height="18" rx="2"/><rect x="38" y="41" width="24" height="18" rx="2"/><rect x="66" y="41" width="24" height="18" rx="2"/>',
    manga:
      '<rect x="15" y="5" width="70" height="90" rx="6"/><path d="M15 38h70M50 38v32M15 70h70"/><ellipse cx="68" cy="22" rx="10" ry="6"/>',
    tv: '<path d="M38 8l12 10 12-10"/><rect x="8" y="18" width="84" height="56" rx="8"/><path d="M42 34v24l22-12zM34 88h32M50 74v14"/>',
    closed: '<rect x="22" y="6" width="56" height="88" rx="6"/><path d="M36 6v88M46 30h22M46 42h16"/>',
    moon: '<path d="M64 12a38 38 0 1 0 24 56 30 30 0 0 1-24-56z"/>',
    anime:
      '<rect x="8" y="14" width="84" height="72" rx="12"/><circle cx="50" cy="50" r="22"/><path d="M43 38v24l21-12z"/>',
  } as const;

  type Obj = { a: keyof typeof art; x: number; y: number; s: number; r: number };
  const far: Obj[] = [
    { a: 'openBook', x: 70, y: 70, s: 0.7, r: -12 },
    { a: 'film', x: 1170, y: 40, s: 0.8, r: 14 },
    { a: 'manga', x: 1440, y: 360, s: 0.6, r: 10 },
    { a: 'closed', x: 820, y: 640, s: 0.55, r: -14 },
  ];
  const near: Obj[] = [
    { a: 'tv', x: 40, y: 700, s: 1, r: -8 },
    { a: 'openBook', x: 1400, y: 760, s: 1.05, r: 8 },
  ];
  const mids: Obj[] = [
    { a: 'moon', x: 630, y: 90, s: 0.6, r: 16 },
    { a: 'manga', x: 300, y: 790, s: 0.8, r: -8 },
    { a: 'closed', x: 1480, y: 150, s: 0.7, r: 12 },
  ];
  const place = (o: Obj) => `translate(${o.x} ${o.y}) rotate(${o.r} ${50 * o.s} ${50 * o.s}) scale(${o.s})`;
</script>

<!--
  The night sky behind every page, like the Yorin Discord banner: a navy sky with a soft glow, tiny twinkling stars,
  and faint outline objects (open book, film strip, manga page, TV, closed book, crescent) drifting slowly in three
  depth layers. Pure SVG and CSS: only transforms and opacity move, and with reduced motion it is a still picture.
-->
<div class="sky" aria-hidden="true">
  <div class="glow"></div>
  <svg class="layer stars" viewBox="0 0 {W} {H}" preserveAspectRatio="xMidYMin slice" focusable="false">
    <g class="tw tw1">
      {#each dust as d, i (i)}<circle cx={d.x} cy={d.y} r={d.r} />{/each}
    </g>
    <g class="tw tw2">
      {#each mid as d, i (i)}<circle cx={d.x} cy={d.y} r={d.r} />{/each}
    </g>
    <g class="tw tw3">
      {#each bright as d, i (i)}<circle cx={d.x} cy={d.y} r={d.r} />{/each}
    </g>
    <g class="gold tw tw2">
      {#each sparks as p, i (i)}<path d={spark(p.x, p.y, p.s)} />{/each}
    </g>
  </svg>
  {#each [{ k: 'far', o: far }, { k: 'mid', o: mids }, { k: 'near', o: near }] as l (l.k)}
    <svg
      class="layer objs {l.k}"
      viewBox="0 0 {W} {H}"
      preserveAspectRatio="xMidYMin slice"
      focusable="false"
    >
      {#each l.o as o, i (i)}
        <g transform={place(o)}>
          <!-- eslint-disable-next-line svelte/no-at-html-tags -- static paths from this file -->
          {@html art[o.a]}
        </g>
      {/each}
    </svg>
  {/each}
</div>

<style>
  .sky {
    --sky-ink: #aab0ff;
    --sky-star: #f6f1e6;
    --sky-gold: #ffc27a;
    position: absolute;
    inset: 0 0 auto 0;
    height: min(1100px, 140vh);
    z-index: -1;
    pointer-events: none;
    overflow: hidden;
    -webkit-mask-image: linear-gradient(#000 60%, transparent);
    mask-image: linear-gradient(#000 60%, transparent);
  }
  .glow {
    position: absolute;
    inset: 0;
    background:
      radial-gradient(60% 50% at 18% 12%, var(--glow-a), transparent 70%),
      radial-gradient(40% 36% at 86% 16%, var(--glow-b), transparent 70%),
      radial-gradient(50% 40% at 62% 62%, var(--glow-c), transparent 70%);
  }
  .layer {
    position: absolute;
    inset: 0;
    width: 100%;
    height: 100%;
    max-width: none;
  }
  .stars circle {
    fill: var(--sky-star);
  }
  .stars .tw1 {
    opacity: 0.55;
  }
  .stars .tw2 {
    opacity: 0.8;
  }
  .stars .gold path {
    fill: var(--sky-gold);
  }
  .objs {
    fill: none;
    stroke: var(--sky-ink);
    stroke-width: 1.2;
    stroke-linecap: round;
    stroke-linejoin: round;
    vector-effect: non-scaling-stroke;
    will-change: transform;
  }
  .objs :global(*) {
    vector-effect: non-scaling-stroke;
  }
  .far {
    opacity: 0.06;
    animation: drift 140s ease-in-out infinite alternate;
    --dx: 22px;
    --dy: -10px;
  }
  .mid {
    opacity: 0.09;
    animation: drift 100s ease-in-out infinite alternate-reverse;
    --dx: -34px;
    --dy: 18px;
  }
  .near {
    opacity: 0.12;
    animation: drift 76s ease-in-out infinite alternate;
    --dx: 52px;
    --dy: -26px;
  }
  @keyframes drift {
    from {
      transform: translate3d(calc(var(--dx) * -1), calc(var(--dy) * -1), 0) rotate(-0.5deg);
    }
    to {
      transform: translate3d(var(--dx), var(--dy), 0) rotate(0.7deg);
    }
  }
  @media (prefers-reduced-motion: no-preference) {
    .tw {
      animation: twinkle 6s ease-in-out infinite;
    }
    .tw1 {
      animation-duration: 9s;
    }
    .tw3 {
      animation-duration: 4.5s;
      animation-delay: -2s;
    }
    @keyframes twinkle {
      50% {
        opacity: 0.3;
      }
    }
  }
  @media (prefers-reduced-motion: reduce) {
    .objs {
      animation: none;
    }
  }
  /* Moonlit (light): indigo outlines and dots on cream. */
  :global(:root[data-theme='light']) .sky {
    --sky-ink: #3436a0;
    --sky-star: #3436a0;
    --sky-gold: #f2a54e;
  }
  :global(:root[data-theme='light']) .far {
    opacity: 0.07;
  }
  :global(:root[data-theme='light']) .stars {
    opacity: 0.5;
  }
  @media (prefers-color-scheme: light) {
    :global(:root:not([data-theme='dark'])) .sky {
      --sky-ink: #3436a0;
      --sky-star: #3436a0;
      --sky-gold: #f2a54e;
    }
    :global(:root:not([data-theme='dark'])) .far {
      opacity: 0.07;
    }
    :global(:root:not([data-theme='dark'])) .stars {
      opacity: 0.5;
    }
  }
</style>
