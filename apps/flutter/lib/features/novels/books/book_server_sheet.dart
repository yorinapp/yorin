/// Adds a book server, or edits one (its address, name and sign-in), after checking that its start page is a catalog
/// the details can open (iOS `BookServerSheet`). The password stays in the secure storage.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../design/haptics.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/ios_type.dart';
import '../../servers/server_widgets.dart';
import '../../sources/sheet_frame.dart';
import '../library/novel_components.dart';
import 'book_catalog_client.dart';
import 'book_servers.dart';
import 'book_widgets.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../l10n/l10n.dart';

/// [initialAddress] fills the address of a new server (the Sources page's Add sheet found an OPDS link).
Future<void> showBookServerSheet(
  BuildContext context, {
  BookServer? editing,
  String initialAddress = '',
  BookServerPreset? initialPreset,
  String initialName = '',
  String initialUser = '',
  VoidCallback? saved,
}) =>
    showSourcesSheet<void>(
      context,
      title: editing == null ? context.l10n.novelsBooksAddServerTitle : context.l10n.novelsBooksEditServer,
      doneLabel: context.l10n.commonCancel,
      heightFactor: 0.92,
      builder: (_) => BookServerSheet(
        editing: editing,
        initialAddress: initialAddress,
        initialPreset: initialPreset,
        initialName: initialName,
        initialUser: initialUser,
        saved: saved,
      ),
    );

class BookServerSheet extends ConsumerStatefulWidget {
  const BookServerSheet({
    super.key,
    this.editing,
    this.initialAddress = '',
    this.initialPreset,
    this.initialName = '',
    this.initialUser = '',
    this.saved,
  });

  final BookServer? editing;
  final String initialAddress;
  final BookServerPreset? initialPreset;
  final String initialName;
  final String initialUser;
  final VoidCallback? saved;

  @override
  ConsumerState<BookServerSheet> createState() => _BookServerSheetState();
}

class _BookServerSheetState extends ConsumerState<BookServerSheet> {
  late BookServerPreset _preset = widget.editing?.preset ??
      widget.initialPreset ??
      (widget.initialAddress.isEmpty ? BookServerPreset.calibreWeb : BookServerPreset.other);
  late final _name = TextEditingController(text: widget.editing?.name ?? widget.initialName);
  late final _address = TextEditingController(text: widget.editing?.address ?? widget.initialAddress);
  late final _user = TextEditingController(text: widget.editing?.userName ?? widget.initialUser);
  final _secret = TextEditingController();
  var _checking = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _address, _user, _secret]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _canSave {
    if (_preset.needsAddress && BookServer.normalizedAddress(_address.text) == null) return false;
    if (_preset == BookServerPreset.kavita && _secret.text.isEmpty && widget.editing?.preset != BookServerPreset.kavita) return false;
    return true;
  }

  static String _explain(BookCatalogError error) => switch (error.kind) {
        BookCatalogErrorKind.unauthorized => currentL10n().novelsBooksRefusedDetails,
        BookCatalogErrorKind.notACatalog => currentL10n().novelsBooksNotOpds,
        _ => error.message,
      };

  Future<void> _save() async {
    if (!_canSave || _checking) return;
    setState(() => _error = null);
    final store = ref.read(bookServerStoreProvider.notifier);
    final editing = widget.editing;
    final normalized = _preset.needsAddress ? BookServer.normalizedAddress(_address.text) ?? '' : BookServer.standardEbooksStart;
    final user = _preset.hasUser ? _user.text.trim() : '';
    var password = _secret.text.trim();
    if (password.isEmpty && editing != null && editing.preset == _preset) password = store.secretOf(editing);
    if (_preset == BookServerPreset.standardEbooks) password = '';
    setState(() => _checking = true);
    final client = BookCatalogClient(
      startUrl: BookServer.startUrlFor(_preset, normalized, password),
      user: user,
      password: _preset == BookServerPreset.kavita ? '' : password,
    );
    try {
      await client.feed(client.startUrl);
    } catch (e) {
      Haptics.play(HapticEvent.failure);
      if (mounted) {
        setState(() {
          _error = _explain(BookCatalogError.from(e));
          _checking = false;
        });
      }
      return;
    }
    await store.save(preset: _preset, name: _name.text, address: normalized, user: user, secret: password, replacing: editing);
    Haptics.play(HapticEvent.success);
    widget.saved?.call();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _remove() async {
    final editing = widget.editing;
    if (editing == null) return;
    await ref.read(bookServerStoreProvider.notifier).remove(editing);
    widget.saved?.call();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _pickPreset() async {
    final picked = await showYorinChoices<BookServerPreset>(context, [for (final p in BookServerPreset.values) YorinMenuChoice(value: p, label: p.title, selected: false)]);
    if (picked != null) setState(() => _preset = picked);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final editing = widget.editing;
    final label = _preset.secretLabel;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (editing == null)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _pickPreset,
              child: SizedBox(
                height: 44,
                child: Row(
                  children: [
                    Text(context.l10n.novelsBooksKind, style: IosType.body.copyWith(color: palette.onSurface)),
                    const Spacer(),
                    Text(_preset.title, style: IosType.body.copyWith(color: palette.secondaryText)),
                    const SizedBox(width: 6),
                    Icon(CupertinoIcons.chevron_up_chevron_down, size: 14, color: palette.secondaryText),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Text(_preset.help, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
          const SizedBox(height: 14),
          ServerField(controller: _name, placeholder: context.l10n.novelsBooksNameOptional, textInputAction: TextInputAction.next),
          if (_preset.needsAddress) ...[
            const SizedBox(height: 10),
            ServerField(controller: _address, placeholder: _preset.addressPrompt, url: true, textInputAction: TextInputAction.next, onChanged: (_) => setState(() {})),
          ],
          if (_preset.hasUser) ...[
            const SizedBox(height: 10),
            ServerField(
              controller: _user,
              placeholder: _preset.userLabel,
              textInputAction: TextInputAction.next,
              autofillHints: [_preset == BookServerPreset.standardEbooks ? AutofillHints.email : AutofillHints.username],
            ),
          ],
          if (label != null) ...[
            const SizedBox(height: 10),
            ServerField(
              controller: _secret,
              placeholder: editing == null ? label : context.l10n.novelsBooksKeepSecret(label),
              obscure: true,
              textInputAction: TextInputAction.go,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _save(),
            ),
          ],
          if (_error != null) ...[const SizedBox(height: 12), BookWarning(_error!)],
          const SizedBox(height: 14),
          ServerButton(
            label: editing == null ? context.l10n.novelsBooksAddServerButton : context.l10n.commonSave,
            busy: _checking,
            onPressed: _canSave ? _save : null,
          ),
          if (editing != null)
            CupertinoButton(
              minimumSize: const Size(44, 44),
              onPressed: _remove,
              child: Text(context.l10n.novelsBooksRemoveServer, style: IosType.body.copyWith(color: context.novelsError)),
            ),
          const SizedBox(height: 8),
          Text(
            context.l10n.novelsBooksServerPrivacy,
            style: IosType.caption.copyWith(color: palette.secondaryText),
          ),
        ],
      ),
    );
  }
}
