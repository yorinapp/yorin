import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/social/core/suggestions.dart';

Suggestion suggestion(String id, {String from = 'friend', String to = 'me', SuggestionStatus status = SuggestionStatus.pending}) =>
    Suggestion(
      id: id,
      fromUser: from,
      toUser: to,
      sourceId: '2499283573021220255',
      mangaUrl: '/manga/$id',
      title: 'Title $id',
      status: status,
      createdAt: DateTime.utc(2026, 12, 1).add(Duration(hours: id.hashCode % 24)),
    );

void main() {
  test('the badge counts pending suggestions to me', () {
    final all = [suggestion('a'), suggestion('b', status: SuggestionStatus.added), suggestion('c', from: 'me', to: 'friend')];
    expect(SuggestionRules.badge(all, 'me'), 1);
    expect(SuggestionRules.sent(all, 'me').single.id, 'c');
  });

  test('answering updates the status', () {
    final all = SuggestionRules.answering([suggestion('a')], {'a'}, SuggestionStatus.dismissed, DateTime.utc(2026, 12, 2));
    expect(all.single.status, SuggestionStatus.dismissed);
  });

  test('pending suggestions already in the library are marked added', () {
    final all = [suggestion('a'), suggestion('b')];
    final added = SuggestionRules.alreadyAdded(all, 'me', inLibrary: (source, url) => url == '/manga/a');
    expect(added, ['a']);
  });

  test('a draft never suggests to its sender and trims the note', () {
    final draft = SuggestionDraft(sourceId: 1, mangaUrl: '/m', title: 'T', sourceName: '  ');
    final rows = draft.rows(from: 'me', to: ['me', 'friend'], note: '  Read it  ');
    expect(rows, hasLength(1));
    expect(rows.single['to_user'], 'friend');
    expect(rows.single['note'], 'Read it');
    expect(draft.sourceName, isNull);
  });
}
