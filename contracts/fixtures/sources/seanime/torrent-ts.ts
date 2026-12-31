/// <reference path="./anime-torrent-provider.d.ts" />
// Example Seanime anime torrent provider in TypeScript, written for Yorin's tests (not a real extension). It reads
// the AniDB ids of the smart-search options, which the shim fills from the ani.zip mapping when the app has none,
// reads the response synchronously and release names with $habari, as Seanime's providers do.

interface Row {
    title: string
    when: string
    bytes: number
    s: number
    l: number
    d: number
    page: string
    file?: string
    magnet?: string
    hash?: string
}

class Provider {
    api = "https://torrents.seanime.example.test"
    static readonly group: string = "Example"

    getSettings(): AnimeProviderSettings {
        return { canSmartSearch: true, smartSearchFilters: ["episodeNumber", "resolution"], supportsAdult: false, type: "main" }
    }

    async search(opts: AnimeSearchOptions): Promise<AnimeTorrent[]> {
        return []
    }

    async smartSearch(opts: AnimeSmartSearchOptions): Promise<AnimeTorrent[]> {
        if (!opts.anidbEID) throw new Error("No anidbEid provided")
        const url = `${this.api}/anidb?aid=${opts.anidbAID}&eid=${opts.anidbEID}&res=${opts.resolution}`
        if (typeof opts.media.startDate !== "object" || typeof opts.media.format !== "string") throw new Error("the Media is incomplete")
        const rows = (await fetch(url)).json() as Row[]
        // Release names are read with $habari, as Seanime's providers do: the wrong episode is left out.
        return rows
            .map((t: Row) => ({ row: t, meta: $habari.parse(t.title) }))
            .filter(({ meta }) => parseInt(meta.episode_number?.[0] ?? "-1") === opts.episodeNumber)
            .map(({ row: t, meta }): AnimeTorrent => ({
                name: t.title, date: t.when, size: t.bytes, formattedSize: "", seeders: t.s, leechers: t.l, downloadCount: t.d,
                link: t.page, downloadUrl: t.file ?? "", magnetLink: t.magnet, infoHash: t.hash, resolution: meta.video_resolution ?? "",
                isBatch: false, episodeNumber: opts.episodeNumber, releaseGroup: meta.release_group ?? Provider.group, isBestRelease: false, confirmed: true,
            }))
    }

    async getTorrentInfoHash(torrent: AnimeTorrent): Promise<string> {
        return torrent.infoHash ?? ""
    }

    async getTorrentMagnetLink(torrent: AnimeTorrent): Promise<string> {
        return torrent.magnetLink!
    }

    async getLatest(): Promise<AnimeTorrent[]> {
        return []
    }
}
