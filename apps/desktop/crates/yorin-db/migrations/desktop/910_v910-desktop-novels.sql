-- Desktop-only Novels tables. The key-value storage of installed LNReader plugins (`@libs/storage`): JSON text per
-- plugin id and key. No foreign keys: it is kept by the plugin id, not by a library row.
CREATE TABLE desktop_novel_plugin_storage(
  plugin_id TEXT NOT NULL,
  key TEXT NOT NULL,
  value TEXT NOT NULL,
  PRIMARY KEY(plugin_id, key)
) WITHOUT ROWID;
