import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../state/app_state.dart';

/// Riverpod provider for the global [AppState] ChangeNotifier.
final appStateProvider = ChangeNotifierProvider<AppState>((ref) => AppState());
