"use strict";
// Loads fine, but asks for a missing module the first time a chapter is parsed.
Object.defineProperty(exports, "__esModule", { value: true });
class Lazy {
    constructor() { this.id = "lazy-needs-module"; this.name = "Lazy"; this.site = "https://novels.example"; this.version = "1.0.0"; }
    async popularNovels() { return []; }
    async searchNovels() { return []; }
    async parseNovel(path) { return { path, name: "x" }; }
    async parseChapter() { return require("@libs/webviewFetch").fetch(); }
}
exports.default = new Lazy();
