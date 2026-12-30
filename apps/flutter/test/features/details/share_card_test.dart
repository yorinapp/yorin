import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/details/share_card.dart';

void main() {
  test('excerpt cuts at a word with an ellipsis', () {
    expect(ShareCardContent.excerpt('short text', 150), 'short text');
    expect(ShareCardContent.excerpt('one two three four', 10), 'one two…');
    expect(ShareCardContent.excerpt('alpha, beta gamma', 8), 'alpha…');
  });

  test('cleaned collapses whitespace and blank lines', () {
    expect(ShareCardContent.cleaned('a\n\n b \t c '), 'a b c');
  });

  test('genres are trimmed, without empties or repeats', () {
    expect(ShareCardContent.cleanGenres([' Action', 'action', '', 'Drama ', 'DRAMA']), ['Action', 'Drama']);
  });

  test('formats match iOS', () {
    expect(ShareCardFormat.post.canvas.width * 3, 1080);
    expect(ShareCardFormat.story.canvas.height, 640);
    expect(ShareCardFormat.post.maxGenres, 5);
    expect(ShareCardFormat.story.descriptionLimit, 280);
  });
}
