/// Library categories, ported from iOS `AppDatabase.swift` (MARK: Categories).
library;

import '../records.dart';
import '../yorin_database.dart';

class CategoryRepository {
  CategoryRepository(this.db);

  final YorinDatabase db;

  /// Categories in their user order (`sort`).
  List<CategoryRecord> all() => db.read(
        (raw) => [for (final r in raw.select('SELECT * FROM categories ORDER BY sort')) CategoryRecord.fromRow(r)],
      );

  Stream<List<CategoryRecord>> watchAll() => db.watch({'categories'}, all);

  /// A new category after the last one. Its `sync_uuid` comes from the schema's trigger.
  CategoryRecord create(String name) => db.write({'categories'}, (raw) {
        final last = raw.select('SELECT MAX(sort) AS m FROM categories').first['m'] as int? ?? -1;
        raw.execute('INSERT INTO categories (name, sort, flags, manga_order) VALUES (?, ?, 0, ?)', [name, last + 1, '']);
        return CategoryRecord.fromRow(raw.select('SELECT * FROM categories WHERE _id = ?', [raw.lastInsertRowId]).first);
      });

  void rename(int id, String name) =>
      db.write({'categories'}, (raw) => raw.execute('UPDATE categories SET name = ? WHERE _id = ?', [name, id]));

  /// Deletes a category; its manga links go with it (foreign key cascade).
  void delete(int id) => db.write(
        {'categories', 'mangas_categories'},
        (raw) => raw.execute('DELETE FROM categories WHERE _id = ?', [id]),
      );

  /// Stores a category's own manga sort: J2K's one-letter sort code in `manga_order`.
  void setSort(int id, String code) => db.write(
        {'categories'},
        (raw) => raw.execute('UPDATE categories SET manga_order = ? WHERE _id = ?', [code, id]),
      );

  /// Drops every category's own sort code so all follow the library sort again. Manual orders are kept.
  void clearSorts() => db.write(
        {'categories'},
        (raw) => raw.execute("UPDATE categories SET manga_order = '' WHERE length(manga_order) = 1"),
      );

  /// Stores the order of categories as given.
  void reorder(List<int> ids) => db.write({'categories'}, (raw) {
        for (var i = 0; i < ids.length; i++) {
          raw.execute('UPDATE categories SET sort = ? WHERE _id = ?', [i, ids[i]]);
        }
      });

  List<int> categoryIdsOf(int mangaId) => db.read((raw) => [
        for (final r in raw.select('SELECT category_id FROM mangas_categories WHERE manga_id = ?', [mangaId]))
          r['category_id'] as int,
      ]);

  /// Replaces the categories of each manga with [categoryIds] (empty = the default category).
  void setCategories(List<int> mangaIds, List<int> categoryIds) => db.write({'mangas_categories'}, (raw) {
        for (final mangaId in mangaIds) {
          raw.execute('DELETE FROM mangas_categories WHERE manga_id = ?', [mangaId]);
          for (final c in categoryIds.where((c) => c != CategoryRecord.defaultId)) {
            raw.execute('INSERT INTO mangas_categories (manga_id, category_id) VALUES (?, ?)', [mangaId, c]);
          }
        }
      });
}
