// Synthetic Hayase torrent source for Yorin's shim tests. Hand-written, not a real site:
// tracker.example.test is answered from the fixture routes.
import AbstractSource from './abstract.js'

const BASE = 'https://tracker.example.test/api'

export default new class ExampleTorrents extends AbstractSource {
  async query (path, options) {
    const params = new URLSearchParamsLite()
    params.set('q', options.titles[0] || '')
    if (options.episode !== undefined) params.set('ep', String(options.episode))
    if (options.resolution) params.set('res', options.resolution)
    if (options.settings && options.settings.trusted) params.set('trusted', '1')
    const res = await options.fetch(BASE + path + '?' + params.toString())
    if (!res.ok) throw new Error('tracker answered ' + res.status)
    const items = await res.json()
    return items
      .filter(i => !options.exclusions.some(x => i.name.includes(x)))
      .map(i => ({
        title: i.name,
        link: i.magnet || i.torrent,
        hash: i.hash,
        seeders: i.seeders,
        leechers: i.leechers,
        downloads: i.completed,
        size: i.bytes,
        date: new Date(i.time * 1000),
        accuracy: 'high',
        type: i.best ? 'best' : undefined
      }))
  }

  // Hayase runs extensions in a worker: they ask `navigator` whether the device is online.
  single (options) { return navigator.onLine && new URLSearchParams({ q: "x" }).toString() === "q=x" ? this.query("/single", options) : [] }
  batch (options) { return this.query('/batch', options) }
  movie (options) { return this.query('/movie', options) }
  async test () {
    const res = await fetch(BASE + '/ping')
    return res.ok && navigator.onLine
  }
}()

// A tiny stand-in so the example needs no URLSearchParams from the host.
function URLSearchParamsLite () { this.list = [] }
URLSearchParamsLite.prototype.set = function (k, v) { this.list.push(encodeURIComponent(k) + '=' + encodeURIComponent(v)) }
URLSearchParamsLite.prototype.toString = function () { return this.list.join('&') }
