// Synthetic Hayase torrent source for Yorin's shim tests that searches by AniDB ids, like extensions whose
// tracker indexes AniDB episodes. Hand-written, not a real site: anidb-tracker.example.test is answered from the
// fixture routes. The app sends only an AniList id; the shim fills anidbAid and anidbEid from ani.zip.
import AbstractSource from './abstract.js'

const BASE = 'https://anidb-tracker.example.test/api'

export default new class ExampleAniDB extends AbstractSource {
  async search (options, batch) {
    if (!options.anidbAid) throw new Error('No anidbAid provided')
    if (!batch && !options.anidbEid) throw new Error('No anidbEid provided')
    const path = batch ? '/anime?aid=' + options.anidbAid : '/episode?aid=' + options.anidbAid + '&eid=' + options.anidbEid
    const res = await options.fetch(BASE + path)
    if (!res.ok) throw new Error('tracker answered ' + res.status)
    return (await res.json()).map(i => ({
      title: i.name,
      link: i.magnet,
      hash: i.hash,
      seeders: i.seeders,
      leechers: i.leechers,
      downloads: i.completed,
      size: i.bytes,
      date: new Date(i.time * 1000),
      accuracy: 'high'
    }))
  }

  single (options) { return this.search(options, false) }
  batch (options) { return this.search(options, true) }
  movie (options) { return this.search(options, true) }
  async test () { return true }
}()
