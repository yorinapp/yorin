import 'package:cupertino_ui/cupertino_ui.dart';

import '../tokens.dart';

/// The accent of the screen being shown (focus rings, glows, progress), as iOS `EnvironmentValues.tvAccent`: Anime
/// and Movies & TV keep their mode's colour, every other section the app accent.
class TvAccent extends InheritedWidget {
  const TvAccent({super.key, required this.color, required super.child});

  final Color color;

  static Color of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TvAccent>()?.color ?? YorinColors.accent;

  @override
  bool updateShouldNotify(TvAccent oldWidget) => color != oldWidget.color;
}
