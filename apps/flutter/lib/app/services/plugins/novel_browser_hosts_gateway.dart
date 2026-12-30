import '../../../features/novels/novel_hooks.dart' show NovelBrowserHostsGateway;
import '../../../sources/novel/novel_browser_mode.dart';

/// The "Load through browser" switches of a plugin's settings (iOS `NovelBrowserHosts`), over the saved set.
class StoreNovelBrowserHostsGateway implements NovelBrowserHostsGateway {
  const StoreNovelBrowserHostsGateway(this.hosts);

  final NovelBrowserHosts hosts;

  @override
  List<String> hostsFor({required String pluginId, required String site}) => hosts.hostsFor(pluginId: pluginId, site: site);

  @override
  bool isOn(String host) => hosts.isOn(host);

  @override
  void setOn(String host, {required bool on}) => hosts.setOn(host, on: on);
}
