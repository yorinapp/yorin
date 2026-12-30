// Synthetic Sora module (async mode) for Yorin's shim tests. Hand-written, not a real site:
// api.sora.example.test is answered from the fixture pages. Uses both fetchv2 and the older fetch.
async function searchResults(keyword) {
  const response = await fetchv2("https://api.sora.example.test/search?q=" + encodeURIComponent(keyword), { "X-Test": "1" });
  const data = await response.json();
  return JSON.stringify(data.items.map(function (i) {
    return { title: i.name, image: i.poster, href: "/show/" + i.id };
  }));
}

async function extractDetails(url) {
  const id = url.split("/").pop();
  const text = await fetch("https://api.sora.example.test/info/" + id);
  const data = JSON.parse(text);
  return JSON.stringify([{ description: data.overview, aliases: data.alt.join(", "), airdate: "Aired: " + data.date }]);
}

async function extractEpisodes(url) {
  const id = url.split("/").pop();
  const response = await fetch("https://api.sora.example.test/episodes/" + id);
  const data = await response.json();
  return JSON.stringify(data.map(function (e) {
    return { href: "https://api.sora.example.test/watch/" + e.id, number: e.n };
  }));
}

async function extractStreamUrl(url) {
  const id = url.split("/").pop();
  const response = await fetchv2("https://api.sora.example.test/streams/" + id, {}, "POST", JSON.stringify({ id: id }));
  const data = await response.json();
  if (data.error) throw new Error(data.error);
  return JSON.stringify({
    streams: ["DUB", data.dub, "SUB", data.sub, { title: "Backup", streamUrl: data.backup, headers: { Referer: "https://api.sora.example.test/" } }],
    subtitles: data.subtitles,
  });
}
