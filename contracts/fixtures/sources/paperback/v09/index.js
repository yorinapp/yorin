// Example Paperback 0.9 bundle written for Yorin's tests (not a real source): the shape the 0.9
// toolchain emits (an IIFE named `source` exporting the extension instance), talking only to
// https://paperback.example.test. The row builders mirror what @paperback/types returns (plain objects).
"use strict";
var source = (function () {
  var BASE = "https://paperback.example.test";

  function row(type, id, props) {
    var o = {};
    for (var k in props) o[k] = props[k];
    o.id = id;
    o.type = type;
    o.isHidden = props.isHidden === true;
    o.isDisabled = props.isDisabled === true;
    return o;
  }
  function Section(id, items) {
    return { type: "listSection", id: typeof id === "string" ? id : id.id, header: id.header, footer: id.footer, items: items.filter(Boolean) };
  }
  function SelectRow(id, props) {
    return row("navigationRow", id, { title: props.title, form: { params: props, getSections: function () { return []; } } });
  }

  function get(path) {
    return Application.scheduleRequest({ url: BASE + path, method: "GET" }).then(function (both) {
      var response = both[0];
      if (response.status === 503) {
        var e = new Error("Cloudflare bypass is required");
        e.type = "cloudflareError";
        e.resolutionRequest = { url: BASE + "/challenge", method: "GET", headers: { "X-Example": "1" } };
        throw e;
      }
      return JSON.parse(Application.arrayBufferToUTF8String(both[1]));
    });
  }

  function SettingsForm() {}
  SettingsForm.prototype.getSections = function () {
    var self = this;
    return [
      Section({ id: "main", header: "Content", footer: "Applies to search" }, [
        row("toggleRow", "adult", { title: "Show adult titles", value: Application.getState("adult") === true, onValueChange: Application.Selector(self, "setAdult") }),
        row("stepperRow", "perPage", { title: "Results per page", value: Application.getState("perPage") || 20, minValue: 10, maxValue: 50, stepValue: 10, loopOver: false, onValueChange: Application.Selector(self, "setPerPage") }),
        SelectRow("quality", { title: "Image quality", value: [Application.getState("quality") || "high"], minItemCount: 1, maxItemCount: 1, options: [{ id: "high", title: "High" }, { id: "low", title: "Data saver" }], onValueChange: Application.Selector(self, "setQuality") }),
        SelectRow("langs", { title: "Languages", value: Application.getState("langs") || ["en"], minItemCount: 1, maxItemCount: 3, options: [{ id: "en", title: "English" }, { id: "fr", title: "French" }, { id: "es", title: "Spanish" }], onValueChange: Application.Selector(self, "setLangs") }),
        row("inputRow", "token", { title: "Access token", value: Application.getSecureState("token") || "", isSecureEntry: true, onValueChange: Application.Selector(self, "setToken") }),
        row("labelRow", "about", { title: "Version", value: "1.2.0" }),
        row("buttonRow", "clear", { title: "Clear cookies", onSelect: Application.Selector(self, "clear") }),
        row("toggleRow", "hidden", { title: "Hidden row", value: false, isHidden: true, onValueChange: Application.Selector(self, "setAdult") }),
      ]),
    ];
  };
  SettingsForm.prototype.setAdult = function (v) { Application.setState(v, "adult"); return Promise.resolve(); };
  SettingsForm.prototype.setPerPage = function (v) { Application.setState(v, "perPage"); return Promise.resolve(); };
  SettingsForm.prototype.setQuality = function (v) { Application.setState(v[0], "quality"); return Promise.resolve(); };
  SettingsForm.prototype.setLangs = function (v) { Application.setState(v, "langs"); return Promise.resolve(); };
  SettingsForm.prototype.setToken = function (v) { Application.setSecureState(v, "token"); return Promise.resolve(); };
  SettingsForm.prototype.clear = function () { return Promise.resolve(); };

  function ExampleExtension() {}
  ExampleExtension.prototype.initialise = function () {
    Application.registerInterceptor("main", Application.Selector(this, "interceptRequest"), Application.Selector(this, "interceptResponse"));
    return Promise.resolve();
  };
  ExampleExtension.prototype.interceptRequest = function (request) {
    var headers = {};
    for (var k in request.headers || {}) headers[k] = request.headers[k];
    headers.Referer = BASE + "/";
    return Promise.resolve({ url: request.url, method: request.method, headers: headers, body: request.body, cookies: request.cookies });
  };
  ExampleExtension.prototype.interceptResponse = function (request, response, data) {
    return Promise.resolve(data);
  };
  ExampleExtension.prototype.getDiscoverSections = function () {
    return Promise.resolve([
      { id: "featured", title: "Popular this week", type: 1 },
      { id: "updates", title: "Fresh chapters", type: 3 },
      { id: "genres", title: "Genres", type: 4 },
    ]);
  };
  ExampleExtension.prototype.getDiscoverSectionItems = function (section, metadata) {
    var page = (metadata && metadata.page) || 1;
    return get("/api/list/" + section.id + "?page=" + page).then(function (data) {
      return {
        items: data.items.map(function (i) {
          return section.type === 3
            ? { type: "chapterUpdatesCarouselItem", mangaId: i.id, chapterId: i.chapter, imageUrl: i.cover, title: i.title }
            : { type: "simpleCarouselItem", mangaId: i.id, imageUrl: i.cover, title: i.title };
        }),
        metadata: data.hasMore ? { page: page + 1 } : undefined,
      };
    });
  };
  ExampleExtension.prototype.getSortingOptions = function () {
    return Promise.resolve([{ id: "relevance", label: "Relevance" }, { id: "newest", label: "Newest" }]);
  };
  ExampleExtension.prototype.getSearchResults = function (query, metadata, sort) {
    var page = (metadata && metadata.page) || 1;
    var adult = Application.getState("adult") === true ? "&adult=1" : "";
    var cf = Application.getState("cfCookies") ? "&cf=" + Application.getState("cfCookies").join(",") : "";
    return get("/api/search?q=" + encodeURIComponent(query.title) + "&sort=" + (sort ? sort.id : "relevance") + adult + cf + "&page=" + page).then(function (data) {
      return {
        items: data.items.map(function (i) { return { mangaId: i.id, title: i.title, imageUrl: i.cover }; }),
        metadata: data.hasMore ? { page: page + 1 } : undefined,
      };
    });
  };
  ExampleExtension.prototype.getMangaDetails = function (mangaId) {
    return get("/api/manga/" + mangaId).then(function (m) {
      return {
        mangaId: mangaId,
        mangaInfo: {
          primaryTitle: m.title,
          secondaryTitles: m.alt,
          thumbnailUrl: m.cover,
          synopsis: m.description,
          contentRating: "SAFE",
          status: m.status,
          author: m.author,
          artist: m.artist,
          tagGroups: [{ id: "genres", title: "Genres", tags: m.genres.map(function (g) { return { id: g.toLowerCase(), title: g }; }) }],
        },
      };
    });
  };
  ExampleExtension.prototype.getChapters = function (sourceManga) {
    return get("/api/manga/" + sourceManga.mangaId + "/chapters").then(function (list) {
      return list.map(function (c, i) {
        return {
          chapterId: c.id,
          sourceManga: sourceManga,
          langCode: "en",
          chapNum: c.number,
          title: c.title,
          volume: c.volume,
          version: c.group,
          publishDate: new Date(c.date),
          sortingIndex: i,
        };
      });
    });
  };
  ExampleExtension.prototype.getChapterDetails = function (chapter) {
    if (chapter.chapterId === "c-web") {
      return this.runInPage().then(function (r) {
        return { id: chapter.chapterId, mangaId: chapter.sourceManga.mangaId, pages: [BASE + "/img/" + r.result.token + ".jpg"] };
      });
    }
    if (chapter.chapterId === "c-bin") {
      // A binary API (think protobuf): the answer's bytes, XOR 0xAA over JSON, arrive as an ArrayBuffer.
      return Application.scheduleRequest({ url: BASE + "/api/chapter-bin/" + chapter.chapterId, method: "GET" }).then(function (both) {
        var bytes = new Uint8Array(both[1]);
        var plain = new Uint8Array(bytes.length);
        for (var i = 0; i < bytes.length; i++) plain[i] = bytes[i] ^ 0xaa;
        var d = JSON.parse(Application.arrayBufferToUTF8String(plain.buffer));
        return { id: chapter.chapterId, mangaId: chapter.sourceManga.mangaId, pages: d.pages };
      });
    }
    return get("/api/chapter/" + chapter.chapterId).then(function (d) {
      if (d.html) return { id: chapter.chapterId, mangaId: chapter.sourceManga.mangaId, type: "html", html: d.html };
      return { id: chapter.chapterId, mangaId: chapter.sourceManga.mangaId, pages: d.pages };
    });
  };
  ExampleExtension.prototype.getSettingsForm = function () {
    return Promise.resolve(new SettingsForm());
  };
  ExampleExtension.prototype.saveCloudflareBypassCookies = function (cookies) {
    Application.setState(cookies.map(function (c) { return c.name; }), "cfCookies");
    return Promise.resolve();
  };
  ExampleExtension.prototype.runInPage = function () {
    return Application.executeInWebView({
      source: { html: "<p>x</p>", baseUrl: BASE + "/", loadCSS: false, loadImages: false },
      inject: "(function(){ return Promise.resolve({ token: 'abc' + (1 + 2) }); })()",
      storage: { cookies: [] },
    });
  };

  // A source whose index entry has no website: the title link comes from `shareUrl`, and a Cloudflare check
  // arrives as a 503 the extension turns into a CloudflareError without a request.
  var SITE = "https://nosite.example.test";
  function ExampleNoSite() {}
  ExampleNoSite.prototype.getMangaDetails = function (mangaId) {
    return Promise.resolve({
      mangaId: mangaId,
      mangaInfo: { primaryTitle: "Nosite " + mangaId, synopsis: "", contentRating: "SAFE", status: "ONGOING", shareUrl: SITE + "/title/" + mangaId, tagGroups: [] },
    });
  };
  ExampleNoSite.prototype.getChapters = function (sourceManga) {
    return Promise.resolve([{ chapterId: "k1", sourceManga: sourceManga, langCode: "en", chapNum: 1, sortingIndex: 0 }]);
  };
  ExampleNoSite.prototype.getChapterDetails = function (chapter) {
    return Application.scheduleRequest({ url: SITE + "/read/" + chapter.chapterId, method: "GET" }).then(function (both) {
      if (both[0].status === 503) {
        var e = new Error("Cloudflare bypass is required");
        e.type = "cloudflareError"; // no request on it: the shim names the page that was asked for
        throw e;
      }
      return { id: chapter.chapterId, mangaId: chapter.sourceManga.mangaId, pages: [SITE + "/img/" + chapter.chapterId + ".jpg"] };
    });
  };
  ExampleNoSite.prototype.saveCloudflareBypassCookies = function () { return Promise.resolve(); };

  return { ExampleExtension: new ExampleExtension(), ExampleNoSite: new ExampleNoSite() };
})();
