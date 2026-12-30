// Synthetic Sora module (normal mode) for Yorin's shim tests. Hand-written, not a real site:
// the host passes each page's HTML; sora.example.test is answered from the fixture pages.
function searchResults(html) {
  const results = [];
  const re = /<a class="item" href="([^"]+)"><img src="([^"]+)"><h3>([^<]+)<\/h3><\/a>/g;
  let m;
  while ((m = re.exec(html)) !== null) {
    results.push({ title: m[3].trim(), image: m[2], href: m[1] });
  }
  return results;
}

function extractDetails(html) {
  const desc = /<p class="desc">([\s\S]*?)<\/p>/.exec(html);
  const aliases = /<span class="aliases">([^<]*)<\/span>/.exec(html);
  const aired = /<span class="aired">([^<]*)<\/span>/.exec(html);
  return [{
    description: desc ? desc[1].trim() : "",
    aliases: aliases ? aliases[1] : "N/A",
    airdate: aired ? aired[1] : "N/A",
  }];
}

function extractEpisodes(html) {
  const episodes = [];
  const re = /<a class="ep" href="([^"]+)" data-num="(\d+)">/g;
  let m;
  while ((m = re.exec(html)) !== null) {
    episodes.push({ href: m[1], number: parseInt(m[2], 10) });
  }
  return episodes;
}

function extractStreamUrl(html) {
  const m = /<source src="([^"]+)"/.exec(html);
  return m ? m[1] : null;
}
