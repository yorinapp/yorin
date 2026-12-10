"use strict";
// Example plugin for the fixture site https://example.test, written for Yorin's tests of generic resolution
// capabilities. Its `resolveBookFile` covers three catalogue patterns: a candidate whose address went stale (the
// book's page has the fresh one), a keyed link that expired (the page hands out a new key), and a waiting page that
// shows a countdown before it reveals the link (also when the page is a non-2xx answer). Every selector and number here
// belongs to this plugin; the app only provides guarded fetches, timers, `reportProgress` and cancellation.
Object.defineProperty(exports, "__esModule", { value: true });
const fetch_1 = require("@libs/fetch");
const progress_1 = require("@libs/progress");
const cheerio_1 = require("cheerio");

const sleep = (ms) => new Promise((done) => setTimeout(done, ms));

class WaitingExamplePlugin {
    constructor() {
        this.id = "example-waiting";
        this.name = "Example Waiting";
        this.icon = "src/en/example/icon.png";
        this.site = "https://example.test";
        this.version = "1.0.0";
    }
    async popularNovels(pageNo, options) { return [{ name: "A Short Tale", path: "novel/short-tale" }]; }
    async searchNovels(term, pageNo) { return []; }
    async parseNovel(novelPath) { return { path: novelPath, name: "A Short Tale", chapters: [] }; }
    async parseChapter(chapterPath) { return ""; }
    async getBookFiles(novelPath) {
        return [
            { url: "/dl/old", format: "epub", name: "A Short Tale.epub" },
            { url: "/keyed/10?key=expired", format: "epub", name: "A Short Tale (keyed).epub" },
            { url: "/wait/5", format: "epub", name: "A Short Tale (waiting).epub" },
        ];
    }
    async resolveBookFile(candidate, novelPath) {
        const path = new URL(candidate.url).pathname;
        if (path.startsWith("/dl/")) {
            // The listed address is stale; the book's page, read now, has the current one.
            (0, progress_1.reportProgress)({ phase: "preparing", message: "Refreshing the link" });
            const res = await (0, fetch_1.fetchApi)(this.site + "/book/9");
            const $ = (0, cheerio_1.load)(await res.text());
            return { url: $("a.fresh-link").attr("href"), format: candidate.format, name: candidate.name };
        }
        if (path.startsWith("/keyed/")) {
            // The key in the candidate expired; the book's page hands out a new one.
            const res = await (0, fetch_1.fetchApi)(this.site + "/book/10");
            const $ = (0, cheerio_1.load)(await res.text());
            return { url: $("a.keyed").attr("href"), format: candidate.format, name: candidate.name };
        }
        if (path.startsWith("/wait/")) {
            const first = await (0, fetch_1.fetchApi)(candidate.url);
            let $ = (0, cheerio_1.load)(await first.text());
            let link = $("a.final").attr("href");
            const seconds = Number($("[data-wait]").attr("data-wait")) || 0;
            if (!link && seconds > 0) {
                // The page shows a countdown; the link appears when it ends.
                for (let left = seconds; left > 0; --left) {
                    (0, progress_1.reportProgress)({ phase: "waiting", message: "Waiting for the download link", remainingSeconds: left });
                    await sleep(1000);
                }
                (0, progress_1.reportProgress)({ phase: "resolving", message: "Reading the page" });
                const again = await (0, fetch_1.fetchApi)(candidate.url);
                $ = (0, cheerio_1.load)(await again.text());
                link = $("a.final").attr("href");
            }
            // No link on a check page: the failure is the page's, so the app reports the browser check.
            if (!link) throw new Error("The page has no download link");
            return { url: link, format: candidate.format, name: candidate.name };
        }
        return candidate;
    }
}
exports.default = new WaitingExamplePlugin();
