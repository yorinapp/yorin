import 'package:collection/collection.dart';

const _deep = DeepCollectionEquality();

/// Value equality for the backup models: two models are equal when their [props] are, lists
/// compared element by element.
mixin BackupValue {
  /// Every field, in declaration order.
  List<Object?> get props;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other.runtimeType == runtimeType &&
          other is BackupValue &&
          _deep.equals(props, other.props));

  @override
  int get hashCode => _deep.hash(props);

  @override
  String toString() => '$runtimeType$props';
}
