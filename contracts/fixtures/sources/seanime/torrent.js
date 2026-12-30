// Example Seanime anime torrent provider written for Yorin's tests (not a real extension).
class Provider {
  api = "https://torrents.seanime.example.test";
  getSettings() {
    return { canSmartSearch: true, smartSearchFilters: ["batch", "episodeNumber", "resolution"], supportsAdult: false, type: "main" };
  }
  async search(opts) {
    return [];
  }
  async smartSearch(opts) {
    const q = "q=" + encodeURIComponent(opts.query) + "&ep=" + opts.episodeNumber + "&batch=" + opts.batch + "&res=" + opts.resolution + "&aid=" + opts.anidbAID + "&id=" + opts.media.id;
    const data = await (await fetch(this.api + "/smart?" + q)).json();
    return data.map((t) => ({
      name: t.title, date: t.when, size: t.bytes, formattedSize: "", seeders: t.s, leechers: t.l, downloadCount: t.d,
      link: t.page, downloadUrl: t.file, magnetLink: t.magnet, infoHash: t.hash, resolution: "1080", isBatch: !!t.batch,
      episodeNumber: opts.episodeNumber, releaseGroup: "Example", isBestRelease: !!t.best, confirmed: !!t.confirmed,
    }));
  }
  async getTorrentInfoHash(torrent) {
    return torrent.link.endsWith("/v/needs-hash") ? "ABCDEFABCDEFABCDEFABCDEFABCDEFABCDEFABCD" : "";
  }
  async getTorrentMagnetLink(torrent) {
    return torrent.magnetLink;
  }
  async getLatest() {
    return [];
  }
}
