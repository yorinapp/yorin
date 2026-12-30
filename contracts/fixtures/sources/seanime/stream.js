// Example Seanime online-streaming provider written for Yorin's tests (not a real extension).
class Provider {
  api = "https://stream.seanime.example.test";
  getSettings() {
    return { episodeServers: ["alpha", "beta"], supportsDub: true };
  }
  async search(opts) {
    const data = await (await fetch(this.api + "/search?q=" + encodeURIComponent(opts.query) + "&dub=" + opts.dub)).json();
    return data.map((r) => ({ id: r.slug, title: r.name, url: this.api + "/a/" + r.slug, subOrDub: opts.dub ? "dub" : "sub" }));
  }
  async findEpisodes(id) {
    const data = await (await fetch(this.api + "/a/" + id + "/episodes")).json();
    return data.map((e) => ({ id: e.key, number: e.n, url: this.api + "/w/" + e.key, title: e.t }));
  }
  async findEpisodeServer(episode, server) {
    if (server === "beta") throw new Error("beta is down");
    const data = await (await fetch(this.api + "/w/" + episode.id + "?server=" + server)).json();
    return {
      server: server,
      headers: { Referer: this.api + "/" },
      videoSources: data.map((s) => ({ url: s.file, type: s.file.endsWith(".m3u8") ? "m3u8" : "mp4", quality: s.q, subtitles: (s.subs || []).map((t, i) => ({ id: String(i), url: t.u, language: t.l, isDefault: i === 0 })) })),
    };
  }
}
