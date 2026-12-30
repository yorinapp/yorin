// Example provider that uses a helper Yorin does not have.
class Provider {
  async search(opts) { return [{ id: CryptoJS.MD5(opts.query).toString(), title: "x" }]; }
  async findChapters() { return []; }
  async findChapterPages() { return []; }
}
