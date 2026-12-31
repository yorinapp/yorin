// Example Seanime online-streaming provider written for Yorin's tests (not a real extension). Its code
// uses `{{domain}}`, which Seanime fills with the user's `domain` setting (else its default) before it
// runs; `{{unknown}}` names no field and stays as it is.
class Provider {
  getSettings() {
    return { episodeServers: ["main"], supportsDub: false };
  }
  async search(opts) {
    const data = (await fetch(`{{domain}}/ajax/search?q=${encodeURIComponent(opts.query)}`)).json();
    return data.map((r) => ({ id: r.slug, title: r.name + " {{unknown}}", url: "{{domain}}/a/" + r.slug, subOrDub: "sub" }));
  }
  async findEpisodes(id) {
    return [];
  }
  async findEpisodeServer(episode, server) {
    return { server: server, headers: {}, videoSources: [] };
  }
}
