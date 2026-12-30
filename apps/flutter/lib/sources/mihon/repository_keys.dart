/// A repository's signing key kept with its address, as native's `extension_store` table keeps `signingKey` next to
/// `index_url` (apps/android/data/.../ExtensionStore, `TrustExtension.isTrusted(..., stores)`). Without it a
/// repository added offline, or restored from a backup, would trust nothing until its index was read again.
///
/// The setting holds one `url<TAB>key` line per repository (a key is a hex string, never holding a tab).
library;

/// The keys by address, as [SourcesLogic.repositoryKey] compares addresses.
Map<String, String> decodeRepositoryKeys(Iterable<String> lines) {
  final keys = <String, String>{};
  for (final line in lines) {
    final tab = line.indexOf('\t');
    if (tab <= 0 || tab == line.length - 1) continue;
    keys[repositoryAddress(line.substring(0, tab))] = line.substring(tab + 1).trim();
  }
  return keys;
}

List<String> encodeRepositoryKeys(Map<String, String> keys) =>
    [for (final MapEntry(:key, :value) in keys.entries) '$key\t$value'];

/// Addresses compared without case, trailing slashes or the scheme's `s`, as native's `SourcesPageModel.key`.
String repositoryAddress(String url) {
  var value = url.trim().toLowerCase();
  while (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  return value.replaceAll('http://', 'https://');
}

/// [lines] with [key] stored for [url] (an empty key forgets it).
List<String> withRepositoryKey(Iterable<String> lines, String url, String? key) {
  final keys = decodeRepositoryKeys(lines);
  final address = repositoryAddress(url);
  if (key == null || key.trim().isEmpty) {
    keys.remove(address);
  } else {
    keys[address] = key.trim();
  }
  return encodeRepositoryKeys(keys);
}

/// [lines] without the keys of repositories that are no longer in [urls].
List<String> pruneRepositoryKeys(Iterable<String> lines, Iterable<String> urls) {
  final kept = {for (final url in urls) repositoryAddress(url)};
  return encodeRepositoryKeys({
    for (final MapEntry(:key, :value) in decodeRepositoryKeys(lines).entries)
      if (kept.contains(key)) key: value,
  });
}

/// What the host is told about the repositories (`configure`'s `repositories`): each address with its stored key.
List<Map<String, Object?>> repositoriesForHost(Iterable<String> urls, Iterable<String> keyLines) {
  final keys = decodeRepositoryKeys(keyLines);
  return [
    for (final url in urls) {'url': url, 'signingKey': ?keys[repositoryAddress(url)]},
  ];
}
