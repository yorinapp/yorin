"use strict";
// Example configurable plugin: declares `pluginSettings` and reads them through `@libs/storage`. A key the user
// never saved reads as the declared default. Makes no network requests.
Object.defineProperty(exports, "__esModule", { value: true });
const storage_1 = require("@libs/storage");

class SettingsExamplePlugin {
    constructor() {
        this.id = "example-settings";
        this.name = "Example Settings";
        this.icon = "src/en/example/icon.png";
        this.site = "https://novels.example";
        this.version = "1.0.0";
        this.pluginSettings = {
            baseUrl: { value: "https://novels.example", label: "Site address", type: "Text" },
            searchPath: { value: "/search", label: "Search path", type: "Text" },
            showDrafts: { value: false, label: "Show drafts", type: "Switch" },
        };
    }
    settings() {
        const s = storage_1.storage;
        return { baseUrl: s.get("baseUrl"), searchPath: s.get("searchPath"), showDrafts: s.get("showDrafts"), other: s.get("notDeclared") ?? null };
    }
    async popularNovels(pageNo, options) {
        const c = this.settings();
        return [{ name: JSON.stringify(c), path: "novel/settings" }];
    }
    async searchNovels(term, pageNo) {
        const c = this.settings();
        return [{ name: term, path: c.baseUrl + c.searchPath + "?q=" + encodeURIComponent(term) }];
    }
    async parseNovel(novelPath) { return { path: novelPath, name: "Settings", chapters: [] }; }
    async parseChapter(chapterPath) { return ""; }
}
exports.default = new SettingsExamplePlugin();
