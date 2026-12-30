// Synthetic Hayase web-seed source for Yorin's shim tests. No network: fixed answers.
class ExampleWebSeeds {
  async single (options) {
    return [
      { title: 'Example Show - ' + options.episode + ' [1080p]', link: 'https://seed.example.test/files/example-show-' + options.episode + '.mkv', hash: '1111111111111111111111111111111111111111', seeders: 0, leechers: 0, downloads: 0, size: 1073741824, date: '2024-04-05T12:00:00Z', accuracy: 'medium' },
      { title: 'Example Show - ' + options.episode + ' (direct)', link: 'https://seed.example.test/direct/example-show-' + options.episode + '.mp4', seeders: 0, leechers: 0, size: 536870912, date: '2024-04-05T12:00:00Z', accuracy: 'low' }
    ]
  }
}
export { ExampleWebSeeds as default }
