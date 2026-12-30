/// The Novel Updates and NovelList login: the site's own login page in a web view (iOS `NovelSiteLoginSheet`). The user
/// logs in on the site; this only reads the session cookie the site sets (never the password) and closes once it is
/// there. Old cookies are cleared before the page loads, and a cookie counts as a new session only after a page has
/// finished loading in the sheet.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../data/tracking/clients/novel_site_clients.dart';
import '../../data/tracking/tracker_id.dart';
import '../../data/tracking/tracking_manager.dart';
import '../../design/haptics.dart';
import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/page_sheet.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../l10n/l10n.dart';

/// Presents the login page of [tracker] (Novel Updates or NovelList) as a page sheet.
Future<void> showNovelSiteLogin(BuildContext context, TrackerId tracker) =>
    showPageSheet<void>(context, (_) => NovelSiteLoginSheet(tracker: tracker));

class NovelSiteLoginSheet extends ConsumerStatefulWidget {
  const NovelSiteLoginSheet({super.key, required this.tracker, this.pollEvery = const Duration(milliseconds: 1500)});

  final TrackerId tracker;

  /// How often the web view's cookies are looked at (the cookie shows up some time after its page has loaded).
  final Duration pollEvery;

  @override
  ConsumerState<NovelSiteLoginSheet> createState() => _NovelSiteLoginSheetState();
}

class _NovelSiteLoginSheetState extends ConsumerState<NovelSiteLoginSheet> {
  WebViewController? _controller;
  Timer? _poll;

  /// The old cookies are gone and the page may load.
  bool _cleared = false;

  /// A page finished loading in this sheet: only then can a cookie be a new session.
  bool _pageLoaded = false;
  bool _checking = false;
  bool _done = false;

  NovelSiteClient get _client => ref.read(trackingManagerProvider.notifier).client(widget.tracker) as NovelSiteClient;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    final client = _client;
    // A session left from before (an expired login) must not be accepted again.
    await client.clearWebSession();
    if (!mounted) return;
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(onPageFinished: (_) => _pageLoaded = true));
    final agent = client.userAgent;
    if (agent != null) await controller.setUserAgent(agent);
    final url = Uri.tryParse(client.loginUrl);
    if (url != null) await controller.loadRequest(url);
    if (!mounted) return;
    setState(() {
      _controller = controller;
      _cleared = true;
    });
    _poll = Timer.periodic(widget.pollEvery, (_) => _check());
  }

  Future<void> _check() async {
    if (_checking || _done || !_pageLoaded) return;
    _checking = true;
    try {
      if (await _client.acceptSession()) {
        _done = true;
        _poll?.cancel();
        Haptics.play(HapticEvent.success);
        await ref.read(trackingManagerProvider.notifier).finishNovelSiteLogin(widget.tracker);
        if (mounted) Navigator.of(context).pop();
      }
    } finally {
      _checking = false;
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final controller = _controller;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(widget.tracker.title),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
        automaticallyImplyLeading: false,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: !_cleared || controller == null
            ? const Center(child: CupertinoActivityIndicator())
            : Uri.tryParse(_client.loginUrl) == null
                ? Center(child: Text(context.l10n.trackingNovelSitePageUnavailable, style: IosType.body.copyWith(color: palette.onSurface)))
                : WebViewWidget(controller: controller),
      ),
    );
  }
}
