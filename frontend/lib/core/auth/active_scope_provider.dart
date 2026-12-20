import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_models.dart';

/// Tracks the currently selected Class Teacher / Subject Teaching scope in the
/// navigation drawer/sidebar so teachers can focus on one class & subject at a
/// time without data getting mashed together across classes.
///
/// `null` means "All My Assigned Classes".
final activeTeachingScopeProvider =
    NotifierProvider<ActiveTeachingScopeNotifier, TeachingScopeModel?>(
  ActiveTeachingScopeNotifier.new,
);

class ActiveTeachingScopeNotifier extends Notifier<TeachingScopeModel?> {
  @override
  TeachingScopeModel? build() => null;

  void select(TeachingScopeModel? scope) {
    state = scope;
  }

  void clear() {
    state = null;
  }
}
