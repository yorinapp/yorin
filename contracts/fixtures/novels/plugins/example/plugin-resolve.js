"use strict";
// Example plugin for the fixture site https://example.test, written for Yorin's tests. Its `getBookFiles` lists
// candidates and `resolveBookFile` turns one into the file's own address right before a download, for three generic
// catalogue patterns: a redirect engine (nothing to resolve, the app follows the 302), a details page holding a fresh
// one-time token, and a landing page with the real link (`a.download-link`). It returns metadata only; the app
// downloads the file natively.
Object.defineProperty(exports, "__esModule", { value: true });
const fetch_1 = require("@libs/fetch");
const cheerio_1 = require("cheerio");

class ResolveExamplePlugin {
    constructor() {
        this.id = "example-resolve";
        this.name = "Example Resolve";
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
            { url: "/download/1", format: "epub", name: "A Short Tale.epub" },
            { url: "/book/123", format: "epub", name: "A Short Tale (details page).epub" },
            { url: "/landing/7", format: "PDF", name: "A Short Tale.pdf" },
        ];
    }
    async resolveBookFile(candidate, novelPath) {
        const path = new URL(candidate.url).pathname;
        if (path.startsWith("/book/")) {
            // The details page carries a one-time token: read it fresh on every download.
            const $ = (0, cheerio_1.load)(await (0, fetch_1.fetchText)(candidate.url));
            const href = $("a#get-file").attr("href");
            return { url: href, format: candidate.format, name: candidate.name, headers: { Referer: candidate.url } };
        }
        if (path.startsWith("/landing/")) {
            const $ = (0, cheerio_1.load)(await (0, fetch_1.fetchText)(candidate.url));
            const href = $("a.download-link").attr("href");
            if (!href) return null;
            return { url: href, format: candidate.format, name: candidate.name };
        }
        if (path.startsWith("/broken/")) return { url: "javascript:void(0)", format: "epub" };
        // A redirect engine: the app follows the redirect itself.
        return candidate;
    }
}
exports.default = new ResolveExamplePlugin();
