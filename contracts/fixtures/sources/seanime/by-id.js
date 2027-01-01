// A demo online-streaming provider whose site is looked up by AniList id: without `opts.media` it finds nothing.
class Provider {
  getSettings() {
    return { episodeServers: ["alpha"], supportsDub: false };
  }

  async search(opts) {
    const media = opts.media;
    if (!media.id) return [];
    const url =
      "https://stream.seanime.example.test/by-id?anilist=" + media.id + "&mal=" + media.idMal + "&year=" + opts.year + "&q=" + encodeURIComponent(opts.query);
    const res = await fetch(url);
    return res.json();
  }

  async findEpisodes() {
    return [];
  }

  async findEpisodeServer() {
    return { videoSources: [] };
  }
}
