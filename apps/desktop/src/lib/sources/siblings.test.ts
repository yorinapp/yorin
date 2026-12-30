import { describe, expect, it } from 'vitest';
import { candidatesForGitHubPage, countIndex, githubRepo, rawUrlForBlob, siblingsOf } from './siblings';

describe('siblings', () => {
  it('a file link offers the other index files in its folder', () => {
    const s = siblingsOf('https://example.org/extensions/index.json');
    expect(s.map((x) => x.kind)).toEqual(['aidokuList', 'mediaRepo', 'novelRepo']);
    expect(s[0]!.urls).toEqual(['https://example.org/extensions/index.min.json']);
    expect(s[2]!.urls.map((u) => u.split('/').pop())).toEqual(['plugins.json', 'plugins.min.json']);
  });
  it("the link's own kind is left out, whichever name it uses", () => {
    expect(siblingsOf('https://example.org/p/plugins.min.json').map((x) => x.kind)).toEqual([
      'mangaRepo',
      'aidokuList',
      'mediaRepo',
    ]);
    expect(siblingsOf('https://example.org/media.JSON').map((x) => x.kind)).toEqual([
      'mangaRepo',
      'aidokuList',
      'novelRepo',
    ]);
  });
  it('other files have no siblings', () => {
    expect(siblingsOf('https://example.org/manifest.json')).toEqual([]);
    expect(siblingsOf('https://example.org/')).toEqual([]);
  });
  it('raw GitHub links keep their branch folder', () => {
    expect(
      siblingsOf('https://raw.githubusercontent.com/example/repo/main/sub/index.min.json')[0]!.urls,
    ).toEqual(['https://raw.githubusercontent.com/example/repo/main/sub/index.json']);
  });
  it('a GitHub page tries the default branch then repo', () => {
    const all = candidatesForGitHubPage('https://github.com/example/extensions');
    expect(all.map((x) => x.kind)).toEqual([
      'mangaRepo',
      'aidokuList',
      'mediaRepo',
      'novelRepo',
      'unsupported',
    ]);
    expect(all[4]!.urls).toEqual([
      'https://raw.githubusercontent.com/example/extensions/HEAD/index.pb',
      'https://raw.githubusercontent.com/example/extensions/repo/index.pb',
    ]);
    expect(all[0]!.urls).toEqual([
      'https://raw.githubusercontent.com/example/extensions/HEAD/index.json',
      'https://raw.githubusercontent.com/example/extensions/repo/index.json',
    ]);
    expect(all[3]!.urls).toHaveLength(4);
  });
  it('a GitHub tree link uses its branch and folder', () => {
    const all = candidatesForGitHubPage('https://github.com/example/extensions.git/tree/dev/lists/');
    expect(all[1]!.urls).toEqual([
      'https://raw.githubusercontent.com/example/extensions/dev/lists/index.min.json',
    ]);
    expect(githubRepo('https://github.com/example/extensions/tree/dev/lists')?.path).toBe('lists');
  });
  it('a raw GitHub folder tries its own files', () => {
    const all = candidatesForGitHubPage('https://raw.githubusercontent.com/example/ext/repo');
    expect(all.at(-1)).toEqual({
      kind: 'unsupported',
      urls: ['https://raw.githubusercontent.com/example/ext/repo/index.pb'],
    });
    expect(all[0]!.urls).toEqual(['https://raw.githubusercontent.com/example/ext/repo/index.json']);
    expect(candidatesForGitHubPage('https://raw.githubusercontent.com/example/ext')).toEqual([]);
    expect(
      candidatesForGitHubPage('https://raw.githubusercontent.com/example/ext/repo/index.min.json'),
    ).toEqual([]);
  });
  it('other pages are not repositories', () => {
    expect(candidatesForGitHubPage('https://example.org/example/extensions')).toEqual([]);
    expect(candidatesForGitHubPage('https://github.com/example')).toEqual([]);
    expect(candidatesForGitHubPage('https://github.com/settings/profile')).toEqual([]);
    expect(candidatesForGitHubPage('https://github.com/example/r/issues/4')).toEqual([]);
  });
  it('blob links read the raw file', () => {
    expect(rawUrlForBlob('https://github.com/a/b/blob/main/x/index.json')).toBe(
      'https://raw.githubusercontent.com/a/b/main/x/index.json',
    );
  });
  it('counts an index', () => {
    expect(countIndex('[{},{}]')).toBe(2);
    expect(countIndex('{"sources":[{}]}')).toBe(1);
    expect(countIndex('nope')).toBe(0);
  });
});
