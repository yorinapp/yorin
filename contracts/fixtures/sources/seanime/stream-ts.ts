/// <reference path="./onlinestream-provider.d.ts" />
// Example Seanime online-streaming provider in TypeScript, written for Yorin's tests (not a real extension). Same
// answers as stream.js, with an enum, a parameter property, typed generics and `satisfies`; it reads the Media
// Seanime passes to search and the response synchronously, as real providers do.

enum Server {
    Alpha = "alpha",
    Beta = "beta",
}

type Row = { file: string; q: string; subs?: { u: string; l: string }[] }

abstract class Base {
    constructor(protected readonly api: string) {}
    protected async get<T>(path: string): Promise<T> {
        const res = await fetch(this.api + path)
        return res.json() as T
    }
}

class Provider extends Base {
    constructor() {
        super("https://stream.seanime.example.test")
    }

    getSettings(): Settings {
        return { episodeServers: [Server.Alpha, Server.Beta], supportsDub: true } satisfies Settings
    }

    async search(opts: SearchOptions): Promise<SearchResult[]> {
        // Seanime always sends a full Media: providers read its startDate and format without checks.
        const start = opts.media.startDate
        if (typeof start.year === "undefined" || opts.media.format.toUpperCase() !== "" || opts.media.romajiTitle !== opts.query) {
            throw new Error("the Media is incomplete")
        }
        const data = await this.get<{ slug: string; name: string }[]>("/search?q=" + encodeURIComponent(opts.query) + "&dub=" + opts.dub)
        return data.map((r) => ({ id: r.slug, title: r.name, url: this.api + "/a/" + r.slug, subOrDub: (opts.dub ? "dub" : "sub") as SubOrDub }))
    }

    async findEpisodes(id: string): Promise<EpisodeDetails[]> {
        const data = await this.get<Array<{ key: string; n: number; t: string }>>(`/a/${id}/episodes`)
        return data.map((e): EpisodeDetails => ({ id: e.key, number: e.n, url: this.api + "/w/" + e.key, title: e.t }))
    }

    async findEpisodeServer(episode: EpisodeDetails, server: string): Promise<EpisodeServer> {
        if (server === Server.Beta) throw new Error("beta is down")
        const data = await this.get<Row[]>("/w/" + episode.id + "?server=" + server)
        return {
            server: server,
            headers: { Referer: this.api + "/" },
            videoSources: data.map((s: Row): VideoSource => ({
                url: s.file,
                type: s.file.endsWith(".m3u8") ? "m3u8" : "mp4",
                quality: s.q,
                subtitles: (s.subs ?? []).map((t, i: number) => ({ id: String(i), url: t.u, language: t.l, isDefault: i === 0 })),
            })),
        }
    }
}
