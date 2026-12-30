// Synthetic Hayase subtitle source for Yorin's shim tests (subs.example.test is answered from the routes).
export default new class ExampleSubtitles {
  async test () { return true }
  async subtitles (options) {
    const res = await fetch('https://subs.example.test/find?anilist=' + options.anilistId + '&ep=' + options.episode)
    const list = await res.json()
    return list.map(s => ({ url: s.file, language: s.lang, name: s.release, format: s.ext }))
  }
}()
