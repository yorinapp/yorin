import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/downloads/storage_location.dart';

void main() {
  test('the chosen folder is shown by its name', () {
    expect(StorageLocation.displayName(''), '');
    expect(StorageLocation.displayName('content://com.android.externalstorage.documents/tree/primary%3AYorin'), 'Yorin');
    expect(
      StorageLocation.displayName('content://com.android.externalstorage.documents/tree/primary%3AFolder%2FSub/document/primary%3AFolder%2FSub'),
      'Sub',
    );
    expect(StorageLocation.displayName('content://com.android.externalstorage.documents/tree/1234-ABCD%3A'), '1234-ABCD');
    expect(StorageLocation.displayName('/storage/emulated/0/Yorin'), 'Yorin');
  });
}
