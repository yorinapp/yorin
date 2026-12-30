// Example Seanime manga provider written for Yorin's tests (not a real extension).
class Provider {
  constructor() {
    this.api = "https://seanime.example.test";
  }
  getSettings() {
    return { supportsMultiLanguage: false, supportsMultiScanlator: false };
  }
  async search(opts) {
    const res = await fetch(this.api + "/manga/search?q=" + encodeURIComponent(opts.query));
    const $ = LoadDoc(await res.text());
    return $("li.result").map((i, el) => ({ id: $(el).attr("data-id"), title: $(el).find("span").text().trim(), image: $(el).find("img").attr("src"), synonyms: [], year: 0 })).get();
  }
  async findChapters(id) {
    const res = await fetch(this.api + "/manga/" + id + "/chapters");
    const data = await res.json();
    return data.map((c, i) => ({ id: c.id, url: this.api + "/read/" + c.id, title: "Chapter " + c.n, chapter: String(c.n), index: i, scanlator: c.group, language: "en", updatedAt: c.at }));
  }
  async findChapterPages(id) {
    const server = $getUserPreference("server");
    const res = await fetch(this.api + "/pages/" + id + "?server=" + server, { headers: { Referer: this.api + "/" } });
    const data = await res.json();
    return data.map((u, i) => ({ url: u, index: i, headers: { Referer: this.api + "/" } })).reverse();
  }
}
