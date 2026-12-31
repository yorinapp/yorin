// Example Paperback 0.8 bundle written for Yorin's tests (not a real source): the UMD shape the 0.8
// toolchain emits (`Sources` with the source class and its Info), built with the cheerio the app
// passes in, talking only to https://paperback08.example.test.
(function (f) {
  if (typeof exports === "object" && typeof module !== "undefined") module.exports = f();
  else this.Sources = f();
})(function () {
  "use strict";
  var BASE = "https://paperback08.example.test";

  var ExampleOldInfo = {
    version: "3.1.0",
    name: "Example Old",
    icon: "icon.png",
    author: "Yorin tests",
    description: "A 0.8 source for the tests",
    contentRating: "EVERYONE",
    websiteBaseURL: BASE,
    language: "English",
  };

  function ExampleOld(cheerio) {
    this.cheerio = cheerio;
    this.stateManager = App.createSourceStateManager();
    this.requestManager = App.createRequestManager({
      requestsPerSecond: 3,
      requestTimeout: 15000,
      interceptor: {
        interceptRequest: function (request) {
          request.headers = Object.assign({}, request.headers || {}, { Referer: BASE + "/" });
          return Promise.resolve(request);
        },
        interceptResponse: function (response) {
          return Promise.resolve(response);
        },
      },
    });
  }

  ExampleOld.prototype.page = function (path) {
    var self = this;
    return this.requestManager.schedule(App.createRequest({ url: BASE, method: "GET", param: path }), 1).then(function (r) {
      return self.cheerio.load(r.data);
    });
  };

  ExampleOld.prototype.cards = function ($) {
    return $("div.card").toArray().map(function (el) {
      var a = $("a.title", el);
      return App.createPartialSourceManga({ mangaId: a.attr("href").split("/").pop(), title: a.text().trim(), image: $("img", el).attr("src") });
    });
  };

  ExampleOld.prototype.getHomePageSections = function (sectionCallback) {
    var self = this;
    var popular = App.createHomeSection({ id: "popular", title: "Popular", type: "singleRowNormal", containsMoreItems: true });
    var latest = App.createHomeSection({ id: "latest", title: "Latest", type: "singleRowNormal", containsMoreItems: false });
    sectionCallback(popular);
    sectionCallback(latest);
    return this.page("/home").then(function ($) {
      latest.items = self.cards($);
      sectionCallback(latest);
    });
  };

  ExampleOld.prototype.getViewMoreItems = function (id, metadata) {
    var self = this;
    var page = (metadata && metadata.page) || 1;
    return this.page("/list/" + id + "?page=" + page).then(function ($) {
      return App.createPagedResults({ results: self.cards($), metadata: $("a.next").length ? { page: page + 1 } : undefined });
    });
  };

  ExampleOld.prototype.getSearchTags = function () {
    return Promise.resolve([
      App.createTagSection({ id: "genres", label: "Genres", tags: [App.createTag({ id: "action", label: "Action" }), App.createTag({ id: "drama", label: "Drama" })] }),
    ]);
  };

  ExampleOld.prototype.supportsTagExclusion = function () {
    return Promise.resolve(true);
  };

  ExampleOld.prototype.getSearchResults = function (query, metadata) {
    var self = this;
    var page = (metadata && metadata.page) || 1;
    var inc = (query.includedTags || []).map(function (t) { return t.id; }).join(",");
    var exc = (query.excludedTags || []).map(function (t) { return t.id; }).join(",");
    return this.page("/search?q=" + encodeURIComponent(query.title || "") + "&inc=" + inc + "&exc=" + exc + "&page=" + page).then(function ($) {
      return App.createPagedResults({ results: self.cards($), metadata: $("a.next").length ? { page: page + 1 } : undefined });
    });
  };

  ExampleOld.prototype.getMangaDetails = function (mangaId) {
    return this.page("/manga/" + mangaId).then(function ($) {
      return App.createSourceManga({
        id: mangaId,
        mangaInfo: App.createMangaInfo({
          titles: [$("h1").text().trim()],
          image: $("img.cover").attr("src"),
          author: $(".author").text().trim(),
          artist: $(".artist").text().trim(),
          desc: $(".description").text().trim(),
          status: $(".status").text().trim(),
          tags: [App.createTagSection({ id: "0", label: "genres", tags: $(".genres a").toArray().map(function (a) { return App.createTag({ id: $(a).text().toLowerCase(), label: $(a).text() }); }) })],
        }),
      });
    });
  };

  ExampleOld.prototype.getChapters = function (mangaId) {
    return this.page("/manga/" + mangaId).then(function ($) {
      return $("ul.chapters li").toArray().map(function (li, i, all) {
        var a = $("a", li);
        return App.createChapter({
          id: a.attr("href").split("/").pop(),
          name: a.text().trim(),
          chapNum: Number($(li).attr("data-number")),
          langCode: "en",
          group: $(".group", li).text().trim() || undefined,
          time: new Date($(li).attr("data-date")),
          sortingIndex: all.length - i,
        });
      });
    });
  };

  ExampleOld.prototype.getChapterDetails = function (mangaId, chapterId) {
    if (chapterId === "k-bin") {
      // A binary API: `rawData` is the answer's bytes (XOR 0xAA over JSON), read through createByteArray.
      return this.requestManager.schedule(App.createRequest({ url: BASE, method: "GET", param: "/chapter-bin/" + mangaId + "/" + chapterId }), 1).then(function (r) {
        var bytes = App.createByteArray(r.rawData);
        var text = "";
        for (var i = 0; i < bytes.length; i++) text += String.fromCharCode(bytes[i] ^ 0xaa);
        return App.createChapterDetails({ id: chapterId, mangaId: mangaId, pages: JSON.parse(text).pages });
      });
    }
    return this.page("/chapter/" + mangaId + "/" + chapterId).then(function ($) {
      return App.createChapterDetails({ id: chapterId, mangaId: mangaId, pages: $("div.reader img").toArray().map(function (img) { return $(img).attr("data-src"); }) });
    });
  };

  ExampleOld.prototype.getSourceMenu = function () {
    var state = this.stateManager;
    return Promise.resolve(
      App.createDUISection({
        id: "main",
        header: "Source Settings",
        isHidden: false,
        rows: function () {
          return Promise.resolve([
            App.createDUISwitch({ id: "dataSaver", label: "Data saver", value: App.createDUIBinding({ get: function () { return state.retrieve("dataSaver").then(function (v) { return v === true; }); }, set: function (v) { return state.store("dataSaver", v); } }) }),
            App.createDUISelect({ id: "lang", label: "Language", options: ["en", "fr"], allowsMultiselect: false, labelResolver: function (o) { return Promise.resolve(o === "en" ? "English" : "French"); }, value: App.createDUIBinding({ get: function () { return state.retrieve("lang").then(function (v) { return v || ["en"]; }); }, set: function (v) { return state.store("lang", v); } }) }),
            App.createDUIStepper({ id: "delay", label: "Delay", min: 0, max: 5, step: 1, value: App.createDUIBinding({ get: function () { return state.retrieve("delay").then(function (v) { return v === undefined || v === null ? 1 : v; }); }, set: function (v) { return state.store("delay", v); } }) }),
            App.createDUINavigationButton({
              id: "account",
              label: "Account",
              form: App.createDUIForm({
                sections: function () {
                  return Promise.resolve([
                    App.createDUISection({
                      id: "login",
                      isHidden: false,
                      rows: function () {
                        return Promise.resolve([
                          App.createDUIInputField({ id: "user", label: "User name", value: App.createDUIBinding({ get: function () { return state.retrieve("user").then(function (v) { return v || ""; }); }, set: function (v) { return state.store("user", v); } }) }),
                          App.createDUIOAuthButton({ id: "oauth", label: "Sign in", authorizeEndpoint: BASE + "/oauth", clientId: "x", responseType: { type: "token" }, successHandler: function () { return Promise.resolve(); } }),
                        ]);
                      },
                    }),
                  ]);
                },
              }),
            }),
            App.createDUIButton({ id: "reset", label: "Reset", onTap: function () { return Promise.resolve(); } }),
          ]);
        },
      })
    );
  };

  ExampleOld.prototype.getCloudflareBypassRequestAsync = function () {
    return Promise.resolve(App.createRequest({ url: BASE, method: "GET", param: "/cf", headers: { "X-Old": "1" } }));
  };

  return { ExampleOld: ExampleOld, ExampleOldInfo: ExampleOldInfo };
});
