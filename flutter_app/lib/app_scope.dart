import 'package:flutter/widgets.dart';

import 'data/repositories/entry_repository.dart';
import 'state/draft_store.dart';
import 'state/entries_controller.dart';
import 'state/files_controller.dart';
import 'state/session_controller.dart';
import 'state/settings_controller.dart';
import 'state/update_controller.dart';

class AppScope extends InheritedNotifier<Listenable> {
  AppScope({
    super.key,
    required SessionController session,
    required this.settings,
    required this.drafts,
    required this.updates,
    required super.child,
  }) : _session = session,
       super(notifier: Listenable.merge([session, settings]));

  final SessionController _session;

  SessionController get session => _session;
  EntriesController get entries => session.entries;
  FilesController get files => session.files;
  EntryRepository get repository => session.repository;
  final SettingsController settings;
  final DraftStore drafts;
  final UpdateController updates;

  static AppScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope 必须在 MaterialApp 之上');
    return scope!;
  }
}
