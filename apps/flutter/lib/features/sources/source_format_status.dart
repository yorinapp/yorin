/// What this app does with each foreign source format on this device: the contract's `formats` table
/// (`contracts/fixtures/sources/format-links.json`, `flutterIos` and `flutterAndroid` columns), kept in step by
/// `test/features/sources/source_format_links_test.dart`. A format that is `missing` says its message in the Add sheet
/// and adds nothing; `works` ones are handled by their own flow.
library;

enum SourceFormatState { works, server, missing, never }

class SourceFormatInfo {
  const SourceFormatInfo({required this.name, required this.flutterIos, required this.flutterAndroid, required this.message});

  final String name;
  final SourceFormatState flutterIos;
  final SourceFormatState flutterAndroid;

  /// Said in words when the format doesn't run here.
  final String message;
}

const sourceFormats = <String, SourceFormatInfo>{
  "mihon": SourceFormatInfo(name: "Mihon extensions", flutterIos: SourceFormatState.missing, flutterAndroid: SourceFormatState.works, message: "Mihon extensions don't run on this device yet"),
  "aniyomi": SourceFormatInfo(name: "Aniyomi extensions", flutterIos: SourceFormatState.missing, flutterAndroid: SourceFormatState.works, message: "Aniyomi extensions don't run on this device yet"),
  "cloudstream": SourceFormatInfo(name: "CloudStream repositories", flutterIos: SourceFormatState.missing, flutterAndroid: SourceFormatState.works, message: "CloudStream repositories don't run on this device yet"),
  "yorin-js": SourceFormatInfo(name: "Yorin JS repositories", flutterIos: SourceFormatState.works, flutterAndroid: SourceFormatState.works, message: "Yorin JS repositories don't run on this device yet"),
  "stremio": SourceFormatInfo(name: "Stremio add-ons", flutterIos: SourceFormatState.works, flutterAndroid: SourceFormatState.works, message: "Stremio add-ons don't run on this device yet"),
  "nuvio": SourceFormatInfo(name: "Nuvio providers", flutterIos: SourceFormatState.works, flutterAndroid: SourceFormatState.works, message: "Nuvio providers don't run on this device yet"),
  "lnreader": SourceFormatInfo(name: "LNReader plugins", flutterIos: SourceFormatState.works, flutterAndroid: SourceFormatState.works, message: "LNReader plugins don't run on this device yet"),
  "aidoku": SourceFormatInfo(name: "Aidoku sources", flutterIos: SourceFormatState.works, flutterAndroid: SourceFormatState.works, message: "Aidoku sources don't run on this device yet"),
  "tsundoku": SourceFormatInfo(name: "Tsundoku extensions", flutterIos: SourceFormatState.works, flutterAndroid: SourceFormatState.works, message: "Tsundoku extensions don't run on this device yet"),
  "sora": SourceFormatInfo(name: "Sora modules", flutterIos: SourceFormatState.works, flutterAndroid: SourceFormatState.works, message: "Sora modules don't run on this device yet"),
  "hayase": SourceFormatInfo(name: "Hayase extensions", flutterIos: SourceFormatState.works, flutterAndroid: SourceFormatState.works, message: "Hayase extensions don't run on this device yet"),
  "paperback": SourceFormatInfo(name: "Paperback repositories", flutterIos: SourceFormatState.works, flutterAndroid: SourceFormatState.works, message: "Paperback repositories don't run on this device yet"),
  "mana": SourceFormatInfo(name: "Mana sources", flutterIos: SourceFormatState.works, flutterAndroid: SourceFormatState.works, message: "Mana sources don't run on this device yet"),
  "seanime": SourceFormatInfo(name: "Seanime extensions", flutterIos: SourceFormatState.works, flutterAndroid: SourceFormatState.works, message: "Seanime extensions don't run on this device yet"),
  "ireader": SourceFormatInfo(name: "IReader repositories", flutterIos: SourceFormatState.works, flutterAndroid: SourceFormatState.works, message: "IReader repositories don't run on this device yet"),
  "kotatsu": SourceFormatInfo(name: "Kotatsu parsers", flutterIos: SourceFormatState.works, flutterAndroid: SourceFormatState.works, message: "Kotatsu parsers don't run on this device yet"),
  "shosetsu": SourceFormatInfo(name: "Shosetsu repositories", flutterIos: SourceFormatState.works, flutterAndroid: SourceFormatState.works, message: "Shosetsu repositories don't run on this device yet"),
  "suwatte": SourceFormatInfo(name: "Suwatte runners", flutterIos: SourceFormatState.works, flutterAndroid: SourceFormatState.works, message: "Suwatte runners don't run on this device yet"),
  "echo": SourceFormatInfo(name: "Echo extensions", flutterIos: SourceFormatState.never, flutterAndroid: SourceFormatState.never, message: "Needs a music player, not in Yorin yet"),
};
