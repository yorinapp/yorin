"use strict";
// Paged variant of the example plugin: the chapter list is split over pages (`parsePage`).
Object.defineProperty(exports, "__esModule", { value: true });
const fetch_1 = require("@libs/fetch");
const novelStatus_1 = require("@libs/novelStatus");
const cheerio_1 = require("cheerio");

class PagedExamplePlugin {
    constructor() {
        this.id = "example-paged";
        this.name = "Example Paged";
        this.icon = "src/en/example/icon.png";
        this.site = "https://novels.example";
        this.version = "2.1.0";
        this.filters = undefined;
    }
    parseChapters(html) {
        const $ = (0, cheerio_1.load)(html);
        return $("ol.chapters li").map((_, li) => {
            const a = $(li).find("a");
            return { name: a.text().trim(), path: a.attr("href").replace(/^\//, ""), releaseTime: $(li).find("time").attr("datetime") || null };
        }).get();
    }
    async popularNovels(pageNo, options) {
        const $ = (0, cheerio_1.load)(await (0, fetch_1.fetchText)(this.site + "/list?sort=popular&genre=all&page=" + pageNo));
        return $("li.novel a").map((_, a) => ({ name: $(a).find("h3").text().trim(), path: $(a).attr("href").replace(/^\//, "") })).get();
    }
    async searchNovels(term, pageNo) { return []; }
    async parseNovel(novelPath) {
        const html = await (0, fetch_1.fetchText)(this.site + "/" + novelPath + "/chapters?page=1");
        const $ = (0, cheerio_1.load)(html);
        return {
            path: novelPath,
            name: "The Silver Moon",
            status: novelStatus_1.NovelStatus.Ongoing,
            totalPages: Number($("ol.chapters").attr("data-pages")),
            chapters: this.parseChapters(html),
        };
    }
    async parsePage(novelPath, page) {
        const html = await (0, fetch_1.fetchText)(this.site + "/" + novelPath + "/chapters?page=" + page);
        return { chapters: this.parseChapters(html) };
    }
    async parseChapter(chapterPath) { return ""; }
}
exports.default = new PagedExamplePlugin();
