/// Settings › Watching › TorBox (the desktop's Debrid › TorBox, `docs/TORBOX.md`): paste the API key, it is checked
/// with TorBox and kept in secure storage; the page then shows the plan. With a key, the add-ons' torrents TorBox has
/// cached play as "TB ⚡" web streams, before every P2P torrent (port of `TorBoxSettingsView`).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/states.dart';
import '../../settings/widgets/settings_controls.dart';
import '../../settings/widgets/settings_group.dart';
import '../../settings/widgets/settings_page.dart';
import '../core/torbox.dart';
import '../providers.dart';
import '../../../l10n/l10n.dart';

class TorBoxSettingsScreen extends ConsumerStatefulWidget {
  const TorBoxSettingsScreen({super.key});

  @override
  ConsumerState<TorBoxSettingsScreen> createState() => _TorBoxSettingsScreenState();
}

class _TorBoxSettingsScreenState extends ConsumerState<TorBoxSettingsScreen> {
  final _key = TextEditingController();
  var _busy = false;
  String? _error;
  String? _accountError;
  var _asked = false;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final service = await ref.read(torBoxServiceProvider.future);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await service.connect(_key.text);
      _key.clear();
      _accountError = null;
    } catch (e) {
      _error = describeError(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _refresh() async {
    final service = await ref.read(torBoxServiceProvider.future);
    try {
      await service.refreshAccount();
    } catch (e) {
      if (mounted) setState(() => _accountError = describeError(e));
    }
  }

  /// "Pro plan · until 5 Jan 2027".
  static String accountLine(TorBoxAccount? account, L10n l10n) {
    if (account == null) return l10n.mediaConnected;
    final plan = account.planName == null ? l10n.mediaConnected : l10n.mediaPlanName(account.planName!);
    final date = account.premiumExpiresAt == null ? null : DateTime.tryParse(account.premiumExpiresAt!);
    if (date == null) return plan;
    return l10n.mediaPlanUntil(plan, date.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(torBoxStateProvider).value;
    final connected = state?.connected ?? false;
    if (connected && state?.account == null && !_asked) {
      _asked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    }
    // iOS: an inset-grouped `Form` with an inline title.
    return SettingsPage(
      title: 'TorBox',
      children: [
        if (state == null)
          const LoadingView()
        else if (connected)
          SettingsGroup(
            hasLeading: false,
            footer: _accountError ?? context.l10n.mediaTorBoxConnectedFooter,
            children: [
              // `LabeledContent("TorBox", value:)`.
              SettingsRow(
                title: 'TorBox',
                detail: _accountError == null ? accountLine(state.account, context.l10n) : context.l10n.mediaCouldNotCheck,
                chevron: false,
              ),
              SettingsButtonRow(
                title: context.l10n.mediaRemoveApiKey,
                destructive: true,
                onTap: () async {
                  final service = await ref.read(torBoxServiceProvider.future);
                  await service.disconnect();
                  if (mounted) setState(() => _accountError = null);
                },
              ),
            ],
          )
        else
          SettingsGroup(
            hasLeading: false,
            footer: _error ?? context.l10n.mediaTorBoxSetupFooter,
            children: [
              // `SecureField("API key")`: no autocapitalisation or autocorrection.
              SettingsRowBody(
                padding: const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 11),
                minHeight: SettingsMetrics.rowHeight,
                child: CupertinoTextField(
                  key: const Key('settings.torbox.key'),
                  controller: _key,
                  placeholder: context.l10n.mediaApiKey,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: const [AutofillHints.password],
                  decoration: null,
                  padding: EdgeInsets.zero,
                  style: TextStyle(fontSize: SettingsMetrics.titleSize, color: context.palette.onSurface),
                  placeholderStyle: TextStyle(
                    fontSize: SettingsMetrics.titleSize,
                    color: CupertinoColors.placeholderText.resolveFrom(context),
                  ),
                  onSubmitted: (_) => _key.text.trim().isEmpty || _busy ? null : _connect(),
                ),
              ),
              ListenableBuilder(
                listenable: _key,
                builder: (_, _) {
                  final empty = _key.text.trim().isEmpty;
                  return _busy
                      ? const SettingsRowBody(
                          minHeight: SettingsMetrics.rowHeight,
                          padding: EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 11),
                          child: Align(alignment: Alignment.centerLeft, child: CupertinoActivityIndicator()),
                        )
                      : SettingsButtonRow(title: context.l10n.mediaConnect, onTap: empty ? null : _connect);
                },
              ),
            ],
          ),
      ],
    );
  }
}
