import 'package:flutter/foundation.dart';

/// Bumped each time the Search tab is selected, so a hand-picked kind lasts only for that visit (iOS
/// `SearchOpenSignal`): the shell calls [opened], `SearchScreen` puts its scope back on the mode's own kind.
class SearchOpenSignal extends ChangeNotifier {
  SearchOpenSignal._();

  static final instance = SearchOpenSignal._();

  /// The Search tab's branch in the shell (`shellTabs`).
  static const branch = 3;

  int _count = 0;
  int get count => _count;

  void opened() {
    _count += 1;
    notifyListeners();
  }
}
