import { describe, expect, it } from 'vitest';
import {
  draftFromParams,
  entryKind,
  failedLine,
  needsAction,
  needsLine,
  serverDraft,
  setupSummary,
  unavailableLine,
} from './setup';
import type { SetupEntry, SetupStatus } from './types';

const e = (key: string, reason: string | null, message: string | null = null): SetupEntry => ({
  key,
  name: key,
  reason,
  message,
});

describe('sign in on a server row', () => {
  it('reads the server from the key, never secrets', () => {
    expect(serverDraft('server:jellyfin:https://m.example.org|ana', 'Mac')).toEqual({
      server: 'jellyfin',
      url: 'https://m.example.org',
      user: 'ana',
      name: 'Mac',
      key: 'server:jellyfin:https://m.example.org|ana',
    });
    // A port keeps its colon; an escaped user comes back whole; a name that is only the address is dropped.
    const d = serverDraft('server:suwayomi:http://h:4567|a%3Ab%7Cc', 'http://h:4567');
    expect(d).toMatchObject({ url: 'http://h:4567', user: 'a:b|c', name: '' });
    expect(serverDraft('addon:stremio:x', 'x')).toBeNull();
  });

  it('opens Sources with the form filled in and the row to set up after', () => {
    const key = 'server:jellyfin:https://m.example.org|ana';
    const href = needsAction(e(key, 'sign_in'))?.href ?? '';
    expect(href.startsWith('/sources?kind=movies&signin=jellyfin')).toBe(true);
    const params = new URL(href, 'https://x.example.org').searchParams;
    expect(draftFromParams(params)).toEqual({
      server: 'jellyfin',
      url: 'https://m.example.org',
      user: 'ana',
      name: key,
      key,
    });
    expect(draftFromParams(new URLSearchParams('kind=movies'))).toBeNull();
    // Other sign-in rows keep their plain link.
    expect(needsAction(e('addon:stremio:stremio-secret://x/0123', 'secret'))?.href).toBe(
      '/sources?kind=movies',
    );
  });
});

describe('setup dialog words', () => {
  it('reads the kind from the key', () => {
    expect(entryKind('repo:yorin-js:https://example.org/index.json')).toBe('repo');
    expect(entryKind('langs')).toBe('langs');
  });

  it('opens the Sources view that fixes a row', () => {
    expect(needsAction(e('addon:stremio:stremio-secret://x/0123', 'secret'))?.href).toBe(
      '/sources?kind=movies',
    );
    expect(needsAction(e('server:jellyfin:https://m.example.org|ana', 'sign_in'))?.label).toBe('Sign in');
    expect(needsAction(e('server:suwayomi:http://h:4567|ana', 'sign_in'))?.href).toMatch(
      /^\/sources\?kind=manga&signin=suwayomi/,
    );
    expect(needsAction(e('server:opds:https://b.example.org|ana', 'sign_in'))?.href).toMatch(
      /^\/sources\?kind=novels&signin=opds/,
    );
    expect(needsAction(e('ext:x:y', 'other'))).toBeNull();
  });

  it('says why in plain words', () => {
    expect(needsLine(e('addon:stremio:x', 'secret'))).toMatch(/private/);
    expect(failedLine(e('ext:yorin-js:a', 'error', 'checksum mismatch'))).toBe('checksum mismatch');
    expect(failedLine(e('ext:yorin-js:a', 'invalid'))).toMatch(/incomplete/);
    expect(unavailableLine(e('ext:mihon-apk:a', 'platform'))).toBe('Android extension');
    expect(unavailableLine(e('widget:1', 'unknown'))).toMatch(/newer/);
  });

  it('groups what waits on a repository under it', () => {
    const repo = {
      ...e('repo:nuvio:https://example.org/plugins.min.json', 'error', 'not a repository'),
      dependents: 385,
    };
    expect(failedLine(repo)).toBe("Plugin repository · 385 providers · couldn't add: not a repository");
    const one = { ...repo, dependents: 1, reason: 'unknown' };
    expect(unavailableLine(one)).toMatch(/^Plugin repository · 1 provider · can't be added/);
  });

  it('summarises the plan for the Account row', () => {
    const st = (result: SetupStatus['result'], running = false): SetupStatus => ({
      enabled: true,
      running,
      result,
    });
    expect(setupSummary(null)).toBe('');
    expect(setupSummary(st(null))).toBe('Shows after your next sync');
    expect(setupSummary(st(null, true))).toBe('Setting up…');
    const r = {
      at: 1,
      ready: [e('a', null), e('b', null)],
      needsYou: [e('c', 'secret')],
      failed: [],
      unavailable: [],
      skipped: [e('d', 'error'), e('f', 'error')],
      changed: 0,
    };
    // Skipped rows are out of the count.
    expect(setupSummary(st(r))).toBe('2 of 3 ready');
    expect(setupSummary(st({ ...r, ready: [], needsYou: [] }))).toBe('Nothing to set up');
  });
});
