"use strict";
// Example LNReader-style plugin for the fixture site https://novels.example, written for Yorin's
// tests. It is shaped like a TypeScript-compiled plugin bundle (CommonJS, `exports.default`).
Object.defineProperty(exports, "__esModule", { value: true });
const fetch_1 = require("@libs/fetch");
const filterInputs_1 = require("@libs/filterInputs");
const novelStatus_1 = require("@libs/novelStatus");
const cheerio_1 = require("cheerio");

class ExamplePlugin {
    constructor() {
        this.id = "example-novels";
        this.name = "Example Novels";
        this.icon = "src/en/example/icon.png";
        this.site = "https://novels.example";
        this.version = "1.0.0";
        this.customJS = "src/en/example/customJS.js"; // never run by Yorin
        this.filters = {
            genre: {
                label: "Genre",
                type: filterInputs_1.FilterTypes.Picker,
                value: "all",
                options: [
                    { label: "All", value: "all" },
                    { label: "Fantasy", value: "fantasy" },
                    { label: "Science fiction", value: "scifi" },
                ],
            },
            completedOnly: { label: "Completed only", type: filterInputs_1.FilterTypes.Switch, value: false },
            tags: {
                label: "Tags",
                type: filterInputs_1.FilterTypes.ExcludableCheckboxGroup,
                value: { include: [], exclude: [] },
                options: [
                    { label: "Magic", value: "magic" },
                    { label: "Space", value: "space" },
                ],
            },
            author: { label: "Author", type: filterInputs_1.FilterTypes.TextInput, value: "", autocomplete: true },
        };
        this.pluginSettings = {
            mirror: { value: "", label: "Mirror host", type: "Text" },
        };
    }
    resolveUrl(path, isNovel) {
        return this.site + "/" + path.replace(/^\/+/, "");
    }
    parseList(html) {
        const $ = (0, cheerio_1.load)(html);
        const novels = [];
        $("li.novel").each((_, el) => {
            const a = $(el).find("a").first();
            const href = a.attr("href");
            if (!href) return;
            novels.push({
                name: $(el).find("h3").text().trim(),
                path: href.replace(/^\//, ""),
                cover: this.site + ($(el).find("img").attr("src") || ""),
            });
        });
        return novels;
    }
    async popularNovels(pageNo, { showLatestNovels, filters }) {
        let url = this.site + "/list?sort=" + (showLatestNovels ? "latest" : "popular");
        url += "&genre=" + filters.genre.value;
        if (filters.completedOnly.value) url += "&completed=1";
        if (filters.tags.value.include && filters.tags.value.include.length) url += "&tag=" + filters.tags.value.include.join(",");
        url += "&page=" + pageNo;
        const html = await (0, fetch_1.fetchText)(url);
        return this.parseList(html);
    }
    async searchNovels(searchTerm, pageNo) {
        const body = new URLSearchParams({ q: searchTerm, page: String(pageNo) });
        const res = await (0, fetch_1.fetchApi)(this.site + "/search", { method: "POST", body });
        return this.parseList(await res.text());
    }
    async parseNovel(novelPath) {
        const html = await (0, fetch_1.fetchText)(this.resolveUrl(novelPath, true));
        const $ = (0, cheerio_1.load)(html);
        const novel = {
            path: novelPath,
            name: $("h1.title").text().trim(),
            cover: this.site + ($("img.cover").attr("src") || ""),
            author: $(".author").text().trim(),
            genres: $(".genres a").map((_, a) => $(a).text().trim()).get().join(","),
            summary: $(".summary").text().trim(),
            status: $(".status").text().trim() === "Completed" ? novelStatus_1.NovelStatus.Completed : novelStatus_1.NovelStatus.Ongoing,
            chapters: [],
        };
        $("ol.chapters li").each((i, li) => {
            const a = $(li).find("a");
            novel.chapters.push({
                name: a.text().trim(),
                path: a.attr("href").replace(/^\//, ""),
                releaseTime: $(li).find("time").attr("datetime") || null,
                chapterNumber: i + 1,
            });
        });
        return novel;
    }
    async parseChapter(chapterPath) {
        const html = await (0, fetch_1.fetchText)(this.resolveUrl(chapterPath, false));
        const $ = (0, cheerio_1.load)(html);
        $("script, .ad").remove();
        return $("div.content").html() || "";
    }
    async getFilterSuggestions(filterKey, query) {
        if (filterKey !== "author") return [];
        const res = await (0, fetch_1.fetchApi)(this.site + "/api/authors?q=" + encodeURIComponent(query));
        const json = await res.json();
        return json.authors.map((name) => ({ label: name, value: name }));
    }
}
exports.default = new ExamplePlugin();
