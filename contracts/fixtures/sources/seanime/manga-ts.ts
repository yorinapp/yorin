/// <reference path="./manga-provider.d.ts" />
// Example Seanime manga provider in TypeScript, written for Yorin's tests (not a real extension). Same answers as
// manga.js; it uses the TypeScript real providers use (typed class fields, interfaces, type aliases, generics,
// `as`, `!`, optional chaining and `??`) and Seanime's own runtime: synchronous `res.text()`/`res.json()` and the
// DocSelection API of LoadDoc.

type ChapterRow = { id: string; n: number; group?: string | null; at: string }

interface PageRequest<T = string> {
    url: T
    index: number
    headers: Record<string, string>
}

class Provider {
    private readonly api: string = "https://seanime.example.test"
    private cache: Map<string, ChapterRow[]> = new Map<string, ChapterRow[]>()

    getSettings(): Settings {
        return { supportsMultiLanguage: false, supportsMultiScanlator: false } as Settings
    }

    async search(opts: QueryOptions): Promise<SearchResult[]> {
        // Seanime's fetch reads synchronously, and LoadDoc gives its DocSelection API: every element
        // handed to each/map/filter is a selection, length() is a method, map() gives an array.
        const res = await fetch(this.api + "/manga/search?q=" + encodeURIComponent(opts.query))
        const $ = LoadDoc(res.text())
        const results: SearchResult[] = []
        $("ul > li").each((i: number, element: DocSelection) => {
            if (!element.hasClass("result") || element.closest("ul").length() !== 1) return
            results.push({
                id: element.attr("data-id")!,
                title: element.find("span").text().trim(),
                image: element.children("img").first().attr("src") ?? "",
                synonyms: [] as string[],
                year: 0,
            })
        })
        const ids: string[] = $("li.result").map((i: number, el: DocSelection) => el.attr("data-id") ?? "")
        const checks: boolean[] = [
            Array.isArray(ids) && ids.join() === "sm1,sm2",
            $("li.result").eq(1).prev().attr("data-id") === "sm1",
            $("li.result").filter((i: number, el: DocSelection) => el.attr("data-id") === "sm2").length() === 1,
            $("li.result").first().siblings().length() === 1 && $("li.result").last().parent().is("ul"),
            $("li.result").first().next().find("span").html() === "Example Kettle",
            $("li.missing").html() === null && $("li.result").attrs()["data-id"] === "sm1" && $("li").data("id") === "sm1",
        ]
        if (checks.indexOf(false) >= 0) throw new Error("DocSelection check " + checks.indexOf(false) + " failed")
        return results
    }

    async findChapters(id: string): Promise<ChapterDetails[]> {
        const res = await fetch(`${this.api}/manga/${id}/chapters`)
        const data = res.json() as ChapterRow[]
        this.cache.set(id, data)
        return data.map((c: ChapterRow, i: number): ChapterDetails => ({
            id: c.id,
            url: this.api + "/read/" + c.id,
            title: "Chapter " + c.n,
            chapter: String(c.n),
            index: i,
            scanlator: c?.group ?? undefined,
            language: "en",
            updatedAt: c.at,
        }))
    }

    async findChapterPages(id: string): Promise<ChapterPage[]> {
        const server = $getUserPreference("server") as string
        const headers: Record<string, string> = { Referer: this.api + "/" }
        const res = await fetch(this.api + "/pages/" + id + "?server=" + server, { headers })
        const data = <string[]>await res.json()
        return data.map((u, i) => this.page<string>(u, i)).reverse() as ChapterPage[]
    }

    private page<T>(url: T, index: number): PageRequest<T> {
        return { url, index, headers: { Referer: this.api + "/" } }
    }
}
