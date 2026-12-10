"use strict";
// Example plugin that also offers whole books as files (`getBookFiles`). Its file list mixes valid entries with
// ones the runtime must drop or clean (bad scheme, unknown format, duplicate url, Cookie/Host headers, …).
Object.defineProperty(exports, "__esModule", { value: true });
const fetch_1 = require("@libs/fetch");

class BookFilesExamplePlugin {
    constructor() {
        this.id = "example-bookfiles";
        this.name = "Example Book Files";
        this.icon = "src/en/example/icon.png";
        this.site = "https://novels.example";
        this.version = "1.0.0";
    }
    async popularNovels(pageNo, options) { return [{ name: "A Short Tale", path: "novel/short-tale" }]; }
    async searchNovels(term, pageNo) { return []; }
    async parseNovel(novelPath) { return { path: novelPath, name: "A Short Tale", chapters: [] }; }
    async parseChapter(chapterPath) { return ""; }
    async getBookFiles(novelPath) {
        const res = await (0, fetch_1.fetchApi)(this.site + "/api/" + novelPath + "/files");
        if (!res.ok) return [];
        const data = await res.json();
        return data.files;
    }
}
exports.default = new BookFilesExamplePlugin();
