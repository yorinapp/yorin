import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { PlaybackSession } from '$lib/media/types';

const api = vi.hoisted(() => ({
  play: vi.fn(),
  playIntro: vi.fn(() => Promise.reject(new Error('no intro'))),
  episodes: vi.fn(() => Promise.resolve([])),
  endSession: vi.fn(() => Promise.resolve()),
  reportProgress: vi.fn(() => Promise.resolve()),
  rememberStream: vi.fn(() => Promise.resolve()),
  refreshStream: vi.fn(() => Promise.resolve<string | null>(null)),
  // The Sources panel's live lookup after Play (batch A): nothing more arrives here.
  streamsLive: vi.fn(() => Promise.resolve()),
}));
vi.mock('$app/navigation', () => ({ goto: vi.fn() }));
vi.mock('$lib/media', () => ({ mediaApi: api }));

const { createPlayback } = await import('./playback.svelte');

function deferred<T>() {
  let resolve!: (v: T) => void;
  const promise = new Promise<T>((r) => (resolve = r));
  return { promise, resolve };
}

const flush = async () => {
  for (let i = 0; i < 10; i++) await new Promise((r) => setTimeout(r, 0));
};

const session = (episodeId: number): PlaybackSession =>
  ({
    sessionId: `s${episodeId}`,
    mediaId: 7,
    episodeId,
    kind: 'tv',
    title: 'Show',
    stream: {
      id: `st${episodeId}`,
      providerName: 'Home server',
      quality: '1080p',
      tags: { audioLangs: [], subLangs: [], hdr: [] },
    },
    alternatives: [],
    subtitles: [],
    skips: [],
    resumeMs: 0,
    proxyUrl: 'http://127.0.0.1/x',
    mpv: { url: 'http://server/x', headers: {} },
  }) as unknown as PlaybackSession;

/** A playback whose engine and close write are under the test's control. */
function setup() {
  const pb = createPlayback();
  pb.video = document.createElement('video');
  const opened: string[] = [];
  vi.spyOn(pb.model, 'open').mockImplementation(async () => {
    opened.push(pb.session!.sessionId);
  });
  vi.spyOn(pb.model, 'close').mockResolvedValue();
  return { pb, opened };
}

beforeEach(() => {
  vi.clearAllMocks();
  api.play.mockImplementation((id: number) => Promise.resolve(session(id)));
});

describe('playback start and stop', () => {
  it('a slow close of the last player never switches off the playback started after it', async () => {
    // Leave /watch without its close button (the page's cleanup stops without waiting), then Resume from Continue
    // watching at once: the old close write is still out when the new start begins.
    const { pb, opened } = setup();
    await pb.start({ episodeId: 1 });
    expect(pb.fatal).toBeNull();
    expect(pb.mode).toBe('full');

    const slowClose = deferred<void>();
    const report = vi.spyOn(pb, 'report');
    report.mockImplementationOnce(() => slowClose.promise).mockResolvedValue();
    const leaving = pb.stop();
    const resuming = pb.start({ episodeId: 2 });
    await resuming;
    expect(pb.mode).toBe('full');
    expect(pb.session?.sessionId).toBe('s2');

    slowClose.resolve();
    await leaving;
    await flush();
    // Before the fix the late close set the mode to "off": audio played under an opaque page (solid blue).
    expect(pb.mode).toBe('full');
    expect(pb.session?.sessionId).toBe('s2');
    expect(opened).toEqual(['s1', 's2']);
  });

  it('a stream that answers after the player was closed is ended, not played', async () => {
    const { pb, opened } = setup();
    const slow = deferred<PlaybackSession>();
    api.play.mockImplementationOnce(() => slow.promise);
    const starting = pb.start({ episodeId: 3 });
    await flush();
    await pb.stop();
    slow.resolve(session(3));
    await starting;
    expect(pb.mode).toBe('off');
    expect(pb.session).toBeNull();
    expect(opened).toEqual([]);
    expect(api.endSession).toHaveBeenCalledWith('s3');
  });

  it('a second start while the first is loading plays only the second', async () => {
    const { pb, opened } = setup();
    const slow = deferred<PlaybackSession>();
    api.play.mockImplementationOnce(() => slow.promise);
    const first = pb.start({ episodeId: 4 });
    await flush();
    await pb.start({ episodeId: 5 });
    slow.resolve(session(4));
    await first;
    expect(pb.mode).toBe('full');
    expect(pb.session?.sessionId).toBe('s5');
    expect(opened).toEqual(['s5']);
  });
});

describe('the next episode (P2P rule 1)', () => {
  const opt = (id: string, providerId: string, p2p: boolean) =>
    ({
      id,
      providerId,
      providerName: providerId.replace('addon:', ''),
      quality: '1080p',
      p2p,
      blocked: null,
      raw: null,
      label: null,
      tags: { resolution: '1080p', sizeBytes: null, audioLangs: [], subLangs: [], hdr: [] },
    }) as unknown as PlaybackSession['stream'];

  type OnList = (list: unknown) => void;
  const live = (list: unknown) =>
    api.streamsLive.mockImplementationOnce(((_id: number, _c: unknown, _a: unknown, on: OnList) => {
      on(list);
      return Promise.resolve();
    }) as never);

  it('starts with the same add-on and kind the last episode played on', async () => {
    const { pb } = setup();
    api.play.mockImplementationOnce((id: number) =>
      Promise.resolve({ ...session(id), stream: opt('tio-p2p-1', 'addon:Seeder', true) }),
    );
    await pb.start({ episodeId: 1, streamId: 'tio-p2p-1' });
    live({
      providers: [{ id: 'addon:Comet' }, { id: 'addon:Seeder' }],
      streams: [
        opt('comet-web', 'addon:Comet', false),
        opt('tio-debrid', 'addon:Seeder', false),
        opt('tio-p2p-2', 'addon:Seeder', true),
      ],
      complete: false,
      pending: [],
    });
    await pb.playEpisode(2);
    expect(api.play).toHaveBeenLastCalledWith(2, 'tio-p2p-2', null, undefined, expect.anything());
  });

  it('Play’s own order when the add-on has nothing for it', async () => {
    const { pb } = setup();
    await pb.start({ episodeId: 1 });
    live({ providers: [], streams: [opt('comet-web', 'addon:Comet', false)], complete: true, pending: [] });
    await pb.playEpisode(2);
    expect(api.play).toHaveBeenLastCalledWith(2, null, null, undefined, expect.anything());
  });
});

describe('switching sources', () => {
  it('Try the next source during a slow switch replaces it, and the late answer is ended, not opened', async () => {
    const { pb, opened } = setup();
    const first = session(1);
    const alt = (id: string) => ({ ...first.stream, id, providerName: id, rank: 1 });
    api.play.mockImplementationOnce(() => Promise.resolve({ ...first, alternatives: [alt('a'), alt('b')] }));
    await pb.start({ episodeId: 1 });
    const slow = deferred<PlaybackSession>();
    api.play.mockImplementationOnce(() => slow.promise);
    expect(pb.tryNext()).toBe(true);
    await flush();
    expect(pb.switching).toBe(true);
    api.play.mockImplementationOnce(() => Promise.resolve({ ...session(1), sessionId: 's9' }));
    expect(pb.tryNext()).toBe(true);
    await flush();
    slow.resolve({ ...session(1), sessionId: 's8' });
    await flush();
    expect(pb.switching).toBe(false);
    expect(opened).toEqual(['s1', 's9']);
    expect(api.endSession).toHaveBeenCalledWith('s8');
  });

  it('a stream that fails while its switch is still opening fails over once the switch is done', async () => {
    const { pb } = setup();
    const first = session(1);
    const alt = (id: string) => ({ ...first.stream, id, providerName: id, rank: 1 });
    api.play.mockImplementationOnce(() => Promise.resolve({ ...first, alternatives: [alt('a'), alt('b')] }));
    await pb.start({ episodeId: 1 });
    const alts = [alt('a'), alt('b')];
    api.play.mockImplementation(() =>
      Promise.resolve({ ...session(1), sessionId: 's2', alternatives: alts }),
    );
    const fail = async () => {
      pb.model.phase = 'error';
    };
    // The switch's open and its two retries (1.5 s apart) all fail.
    vi.spyOn(pb.model, 'open')
      .mockImplementationOnce(fail)
      .mockImplementationOnce(fail)
      .mockImplementationOnce(fail);
    expect(pb.tryNext()).toBe(true);
    await flush();
    expect(api.play).toHaveBeenCalledTimes(2);
    await new Promise((r) => setTimeout(r, 1600));
    await flush();
    await new Promise((r) => setTimeout(r, 1600));
    await flush();
    expect(api.play).toHaveBeenCalledTimes(3);
    expect(api.play.mock.calls[2]?.[1]).toBe('b');
  });

  it('a stream that fails to start gets one quick retry before failover, and a working retry stays on it', async () => {
    const { pb, opened } = setup();
    const first = session(1);
    const alt = (id: string) => ({ ...first.stream, id, providerName: id, rank: 1 });
    api.play.mockImplementationOnce(() => Promise.resolve({ ...first, alternatives: [alt('a')] }));
    pb.init();
    const open = vi.spyOn(pb.model, 'open');
    open
      .mockImplementationOnce(async () => {
        opened.push(pb.session!.sessionId);
        pb.model.phase = 'error';
      })
      .mockImplementationOnce(async () => {
        opened.push(pb.session!.sessionId);
        pb.model.phase = 'ready';
      });
    await pb.start({ episodeId: 1 });
    await flush();
    expect(pb.failingOver).toBe(true);
    await new Promise((r) => setTimeout(r, 1600));
    await flush();
    expect(api.play).toHaveBeenCalledTimes(1);
    expect(opened).toEqual(['s1', 's1']);
  });
});

describe('playback policy (streaming reliability)', () => {
  const alt = (first: PlaybackSession, id: string, extra = {}) => ({
    ...first.stream,
    id,
    providerName: id,
    rank: 1,
    ...extra,
  });
  /** Starts episode 1 with `alts`, then lets `fails` errors out of the engine in order; null = opens fine. */
  async function started(alts: string[], opens: (string | null)[], session1: Partial<PlaybackSession> = {}) {
    const { pb } = setup();
    const first = session(1);
    api.play.mockImplementationOnce(() =>
      Promise.resolve({ ...first, ...session1, alternatives: alts.map((a) => alt(first, a)) }),
    );
    pb.init();
    const calls: { start: number | null | undefined; engine: string }[] = [];
    const open = vi.spyOn(pb.model, 'open');
    for (const err of opens)
      open.mockImplementationOnce(async (_engine, req) => {
        calls.push({ start: req.start, engine: pb.engineKind });
        if (err) {
          pb.model.error = err;
          pb.model.phase = 'error';
        } else pb.model.phase = 'ready';
      });
    await pb.start({ episodeId: 1 });
    await flush();
    return { pb, calls, open };
  }

  it('a gone file (404) fails over at once, without a retry or an engine switch', async () => {
    const { calls } = await started(['a'], ['HTTP error 404 Not Found']);
    expect(api.play).toHaveBeenCalledTimes(2);
    expect(api.play.mock.calls[1]?.[1]).toBe('a');
    expect(calls).toHaveLength(1);
  });

  it('a decoder error at the start opens the same stream once in the other engine', async () => {
    const { pb } = setup();
    const first = session(1);
    api.play.mockImplementationOnce(() => Promise.resolve({ ...first, alternatives: [alt(first, 'a')] }));
    pb.init();
    const engines: string[] = [];
    vi.spyOn(pb.model, 'open')
      .mockImplementationOnce(async () => {
        // libmpv was playing it (the webview has a video element to switch to).
        pb.engineKind = 'mpv';
        engines.push(pb.engineKind);
        pb.model.error = 'decode error';
        pb.model.phase = 'error';
      })
      .mockImplementationOnce(async () => {
        engines.push(pb.engineKind);
        pb.model.phase = 'ready';
      });
    await pb.start({ episodeId: 1 });
    await flush();
    expect(engines).toEqual(['mpv', 'hls.js']);
    expect(api.play).toHaveBeenCalledTimes(1);
  });

  it('a transient error mid-play reopens the same stream at the same position', async () => {
    const { pb, calls } = await started(['a'], [null, null]);
    pb.model.phase = 'ready';
    pb.model.paused = false;
    pb.model.position = 100;
    await flush();
    pb.model.error = 'HTTP error 503';
    pb.model.phase = 'error';
    await flush();
    expect(pb.failingOver).toBe(true);
    await new Promise((r) => setTimeout(r, 1600));
    await flush();
    expect(calls).toHaveLength(2);
    expect(calls[1]?.start).toBe(100);
    expect(api.play).toHaveBeenCalledTimes(1);
  });

  it('a stream that keeps failing mid-play fails over keeping the position', async () => {
    const err = 'HTTP error 503';
    const { pb } = await started(['a'], [null, err, err]);
    pb.model.phase = 'ready';
    pb.model.paused = false;
    pb.model.position = 100;
    await flush();
    api.play.mockImplementation(() => Promise.resolve({ ...session(1), sessionId: 's2' }));
    pb.model.error = err;
    pb.model.phase = 'error';
    await flush();
    await new Promise((r) => setTimeout(r, 1600));
    await flush();
    await new Promise((r) => setTimeout(r, 1600));
    await flush();
    expect(api.play).toHaveBeenCalledTimes(2);
    expect(api.play.mock.calls[1]?.[1]).toBe('a');
    expect(pb.session?.sessionId).toBe('s2');
  });

  it('a 403 on a signed link asks the add-on for a fresh one once, and plays it at the same position', async () => {
    const first = session(1);
    const { pb, calls } = await started(['a'], [null, null], {
      mpv: { ...first.mpv, url: 'http://server/x?token=abc' },
    });
    pb.model.phase = 'ready';
    pb.model.paused = false;
    pb.model.position = 50;
    await flush();
    api.refreshStream.mockResolvedValueOnce('fresh');
    api.play.mockImplementationOnce(() => Promise.resolve({ ...session(1), sessionId: 's2' }));
    pb.model.error = 'HTTP error 403 Forbidden';
    pb.model.phase = 'error';
    await flush();
    expect(api.refreshStream).toHaveBeenCalledTimes(1);
    expect(api.play.mock.calls[1]?.[1]).toBe('fresh');
    expect(pb.session?.sessionId).toBe('s2');
    expect(calls).toHaveLength(2);
  });

  it('a ready stream paused before its first frame keeps its start clock reset', async () => {
    const { pb } = await started(['a'], [null]);
    pb.model.phase = 'ready';
    pb.model.paused = true;
    await new Promise((r) => setTimeout(r, 1200));
    await flush();
    expect(api.play).toHaveBeenCalledTimes(1);
    expect(pb.session?.sessionId).toBe(session(1).sessionId);
  });

  it('never fails over to an uncached debrid stream', async () => {
    const { pb } = setup();
    const first = session(1);
    api.play.mockImplementationOnce(() =>
      Promise.resolve({ ...first, alternatives: [alt(first, 'u', { uncachedDebrid: true })] }),
    );
    pb.init();
    vi.spyOn(pb.model, 'open').mockImplementationOnce(async () => {
      pb.model.error = 'HTTP error 404';
      pb.model.phase = 'error';
    });
    await pb.start({ episodeId: 1 });
    await flush();
    expect(api.play).toHaveBeenCalledTimes(1);
    expect(pb.sourcesLeft).toBe(0);
  });
});
