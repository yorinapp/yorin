// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class L10nEn extends L10n {
  L10nEn([String locale = 'en']) : super(locale);

  @override
  String get accountAFriend => 'A friend';

  @override
  String get accountAccept => 'Accept';

  @override
  String get accountActivity => 'Activity';

  @override
  String accountActivityAdded(String name) {
    return '$name added';
  }

  @override
  String get accountActivityEmpty =>
      'Friends who share their activity show what they add here.';

  @override
  String accountActivityFinished(String name) {
    return '$name finished';
  }

  @override
  String accountActivityRated(String name) {
    return '$name rated';
  }

  @override
  String accountActivityStarted(String name) {
    return '$name started';
  }

  @override
  String get accountAdd => 'Add';

  @override
  String get accountAddAFriend => 'Add a friend';

  @override
  String get accountAddFriendFooter =>
      'Swap codes with a friend. You see each other\'s recommendations, and activity if they share it.';

  @override
  String get accountAddFriendsFirst =>
      'Add friends in Settings › Yorin account › Friends first.';

  @override
  String get accountAddNoteOptional => 'Add a note (optional)';

  @override
  String accountAddToLibrary(String title) {
    return 'Add $title to library';
  }

  @override
  String accountAgoDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days ago',
      one: '1 day ago',
    );
    return '$_temp0';
  }

  @override
  String accountAgoHr(int count) {
    return '$count hr ago';
  }

  @override
  String accountAgoMin(int count) {
    return '$count min ago';
  }

  @override
  String accountAgoMo(int count) {
    return '$count mo ago';
  }

  @override
  String accountAgoWk(int count) {
    return '$count wk ago';
  }

  @override
  String accountAgoYr(int count) {
    return '$count yr ago';
  }

  @override
  String get accountAnotherDevice => 'another device';

  @override
  String get accountApprove => 'Approve';

  @override
  String get accountApproveASignIn => 'Approve a sign-in';

  @override
  String get accountApproveFooter =>
      'On the new device, choose Sign in with your phone, then scan the code it shows.';

  @override
  String get accountApproveSubtitle =>
      'Scan the code on a TV, computer or another phone';

  @override
  String get accountCameraUnavailable => 'The camera isn\'t available here.';

  @override
  String get accountCancelRequest => 'Cancel request';

  @override
  String get accountChange => 'Change';

  @override
  String accountChangesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count changes',
      one: '1 change',
    );
    return '$_temp0';
  }

  @override
  String accountChangesFromOthers(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count changes from your other devices',
      one: '1 change from your other devices',
    );
    return '$_temp0';
  }

  @override
  String get accountCheckAgain => 'Check again';

  @override
  String get accountCheckPhoneShows => 'Check that the phone shows';

  @override
  String get accountChooseSyncFolder => 'Choose sync folder';

  @override
  String accountClockOf(String position, String length) {
    return '$position of $length';
  }

  @override
  String get accountClosedBeta =>
      'Yorin accounts are in a closed beta. Everything still works on this device; your library syncs as soon as you\'re in.';

  @override
  String get accountCodeExpired => 'The code expired.';

  @override
  String get accountContinueOn => 'Continue on';

  @override
  String accountContinueOnShareFooter(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPad': 'iPad',
      'iPhone': 'iPhone',
      'phone': 'phone',
      'other': 'computer',
    });
    String _temp1 = intl.Intl.selectLogic(device, {
      'iPad': 'iPad',
      'iPhone': 'iPhone',
      'phone': 'phone',
      'other': 'computer',
    });
    return 'Your other signed-in devices show “Continue on” with what this $_temp0 is watching or reading. Only you can see it, and it’s removed after 30 days. Off: this $_temp1 stops sharing and clears what it shared.';
  }

  @override
  String get accountContinueOnShowFooter =>
      'Off hides the Continue on cards and hints on this device.';

  @override
  String accountContinueWith(String provider) {
    return 'Continue with $provider';
  }

  @override
  String get accountContinuity => 'Continuity';

  @override
  String get accountContinuityFooter =>
      'Handoff works between devices signed in with the same Apple ID and with Handoff on in iOS Settings.';

  @override
  String accountCouldntOpen(String title, String error) {
    return 'Couldn\'t open $title: $error';
  }

  @override
  String accountDAgo(int count) {
    return '$count d ago';
  }

  @override
  String get accountDataReady => 'Your data is ready';

  @override
  String accountDateTime(int day, String month, String year, String time) {
    return '$day $month $year at $time';
  }

  @override
  String accountDaysAgo(int count) {
    return '$count days ago';
  }

  @override
  String get accountDecline => 'Decline';

  @override
  String get accountDeleteAccount => 'Delete account';

  @override
  String get accountDeleteMessage =>
      'This deletes your Yorin account, your cloud library and your friends for good. The library on this device stays. Type DELETE to confirm.';

  @override
  String get accountDeleteTitle => 'Delete your account?';

  @override
  String get accountDevice => 'Device';

  @override
  String accountDeviceAgo(String device, String ago) {
    return '$device · $ago';
  }

  @override
  String get accountDeviceName => 'Device name';

  @override
  String get accountDevices => 'Devices';

  @override
  String get accountDevicesFooter =>
      'Swipe to remove a device from this list. It stays signed in until it next talks to Yorin.';

  @override
  String get accountDismiss => 'Dismiss';

  @override
  String get accountDismissFromFriends => 'Dismiss From friends';

  @override
  String get accountDisplayName => 'Display name';

  @override
  String get accountDontSetUpHere => 'Don\'t set up here';

  @override
  String get accountEarlier => 'Earlier';

  @override
  String accountExpiresIn(int minutes, String seconds) {
    return 'Expires in $minutes:$seconds';
  }

  @override
  String accountExportFileName(String date) {
    return 'Yorin account $date';
  }

  @override
  String get accountExportMyData => 'Export my data';

  @override
  String get accountExportSubtitle => 'Everything in your account, as JSON';

  @override
  String get accountFailed => 'Failed';

  @override
  String get accountFilterAll => 'All';

  @override
  String get accountFilterAnime => 'Anime';

  @override
  String get accountFilterBooks => 'Books';

  @override
  String get accountFilterManga => 'Manga';

  @override
  String get accountFilterMoviesTv => 'Movies & TV';

  @override
  String get accountFindOnAnotherSource => 'Find on another source';

  @override
  String get accountForYou => 'For you';

  @override
  String accountForYouCount(int count) {
    return 'For you ($count)';
  }

  @override
  String get accountForget => 'Forget';

  @override
  String get accountFriend => 'Friend';

  @override
  String get accountFriendCode => 'Friend code';

  @override
  String accountFriendCodeLabel(String code) {
    return 'Friend code $code. Copy';
  }

  @override
  String accountFriendRequests(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count friend requests',
      one: '1 friend request',
    );
    return '$_temp0';
  }

  @override
  String get accountFriends => 'Friends';

  @override
  String get accountFriendsCodePlaceholder => 'Friend\'s code';

  @override
  String get accountFriendsSubtitle => 'Add friends, recommendations, activity';

  @override
  String accountFriendsTabCount(int count) {
    return 'Friends ($count)';
  }

  @override
  String get accountFromFriends => 'From friends';

  @override
  String accountFromName(String name) {
    return 'From $name';
  }

  @override
  String get accountFromYourOtherDevices => 'From your other devices';

  @override
  String accountHAgo(int count) {
    return '$count h ago';
  }

  @override
  String get accountHandoff => 'Handoff';

  @override
  String get accountHandoffSubtitle =>
      'Continue the manga or chapter on another device';

  @override
  String get accountHide => 'Hide';

  @override
  String accountHideHint(String device) {
    return 'Hides this card until $device shares something newer';
  }

  @override
  String accountHoursAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hours ago',
      one: '1 hour ago',
    );
    return '$_temp0';
  }

  @override
  String accountInFolder(String folder) {
    return 'In $folder';
  }

  @override
  String get accountInLibrary => 'In library';

  @override
  String accountInstallSource(String source) {
    return 'Install $source';
  }

  @override
  String get accountInviteCode => 'Invite code';

  @override
  String get accountJoin => 'Join';

  @override
  String get accountJustNow => 'just now';

  @override
  String get accountKindAnime => 'Anime';

  @override
  String get accountKindBook => 'Book';

  @override
  String get accountKindManga => 'Manga';

  @override
  String get accountKindMovie => 'Movie';

  @override
  String get accountKindTv => 'TV';

  @override
  String get accountLastMonth => 'last month';

  @override
  String get accountLastWeek => 'last week';

  @override
  String get accountLastYear => 'last year';

  @override
  String get accountLibraryProgressCategories =>
      'Library, progress and categories';

  @override
  String get accountMarkAllAsSeen => 'Mark all as seen';

  @override
  String get accountMarkAsSeen => 'Mark as seen';

  @override
  String accountMinAgo(int count) {
    return '$count min ago';
  }

  @override
  String accountMinutesAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutes ago',
      one: '1 minute ago',
    );
    return '$_temp0';
  }

  @override
  String accountMissingSourceBody(String device, String unit, int page) {
    return 'Your $device read $unit from this source. Install it to continue at page $page, or find the same title on a source you have.';
  }

  @override
  String get accountMissingSourceFooter =>
      'Shows and movies never stop here: they play from the add-ons you have, at the same position, with a note naming the one used.';

  @override
  String accountMonthsAgo(int count) {
    return '$count months ago';
  }

  @override
  String get accountNeedsYou => 'Needs you';

  @override
  String accountNewCount(int count) {
    return '$count new';
  }

  @override
  String accountNewCountHeader(int count) {
    return 'New · $count';
  }

  @override
  String accountNewRecommendations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new recommendations',
      one: '1 new recommendation',
    );
    return '$_temp0';
  }

  @override
  String accountNewTitles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new titles',
      one: '1 new title',
    );
    return '$_temp0';
  }

  @override
  String get accountNewestFirst => 'Newest first';

  @override
  String get accountNextAutomaticSync => 'Next automatic sync';

  @override
  String get accountNextTimeAppOpens => 'Next time the app opens';

  @override
  String get accountNoFriendsYet => 'No friends yet.';

  @override
  String get accountNoOneHasCode =>
      'No one has that code. Check it and try again.';

  @override
  String get accountNoOtherDevices => 'No other devices yet.';

  @override
  String get accountNoRecommendations => 'No recommendations yet';

  @override
  String get accountNoRecommendationsText =>
      'When a friend recommends a title to you, it shows up here.';

  @override
  String get accountNotASignInCode => 'That isn\'t a Yorin sign-in code.';

  @override
  String get accountNotInBuild => 'Accounts aren\'t set up in this build.';

  @override
  String get accountNotNow => 'Not now';

  @override
  String get accountNotOnThisDevice => 'Not on this device';

  @override
  String get accountNotSetUpHere => 'Not set up on this device';

  @override
  String get accountNotSharing => 'Not sharing';

  @override
  String get accountNotSignedIn => 'Not signed in';

  @override
  String get accountNotSyncedYet => 'Not synced yet';

  @override
  String get accountNothingFromAccount => 'Nothing from your account yet';

  @override
  String get accountNothingHereYet => 'Nothing here yet';

  @override
  String get accountNow => 'now';

  @override
  String get accountNowFriends => 'You\'re now friends.';

  @override
  String get accountOnWaitlist => 'You\'re on the waitlist';

  @override
  String get accountOtherDevices => 'Other devices';

  @override
  String get accountOtherDevicesFooter =>
      'Swipe to forget a device you no longer use. What it synced stays.';

  @override
  String get accountOwnCode => 'That\'s your own code.';

  @override
  String accountPage(int page) {
    return 'page $page';
  }

  @override
  String accountPageOf(int page, int total) {
    return 'page $page of $total';
  }

  @override
  String accountPairCode(String code) {
    return 'Pair code $code';
  }

  @override
  String get accountPasteCodeLink => 'Paste the code\'s link';

  @override
  String accountPeerSubtitle(String brand, int count) {
    return '$brand · $count in library';
  }

  @override
  String accountPendingFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count device files are still downloading from iCloud. They\'re read on the next sync.',
      one: '1 device file is still downloading from iCloud. They\'re read on the next sync.',
    );
    return '$_temp0';
  }

  @override
  String accountPlayingOn(String device) {
    return 'Playing on $device';
  }

  @override
  String accountReadHereFrom(int page) {
    return 'Read here from page $page';
  }

  @override
  String accountReadingNow(String title) {
    return 'Reading now · $title';
  }

  @override
  String accountReadyOf(int ready, int total) {
    return '$ready of $total ready';
  }

  @override
  String get accountRecommend => 'Recommend';

  @override
  String get accountRecommendationsAndActivity =>
      'Recommendations and activity';

  @override
  String accountRecommends(String sender) {
    return '$sender recommends';
  }

  @override
  String get accountRequestSent =>
      'Request sent. You\'re friends once they accept.';

  @override
  String get accountRequests => 'Requests';

  @override
  String get accountRowNotSynced => 'Yorin account · not synced yet';

  @override
  String get accountRowPaused => 'Yorin account · sync paused';

  @override
  String accountRowSynced(String ago) {
    return 'Yorin account · synced $ago';
  }

  @override
  String get accountRowSyncing => 'Yorin account · syncing…';

  @override
  String get accountRowWaitlist => 'Yorin account · on the waitlist';

  @override
  String accountSavedTo(String path) {
    return 'Saved to $path';
  }

  @override
  String get accountScanAgain => 'Scan again';

  @override
  String get accountScanWithSignedInPhone =>
      'Scan a code with a phone that\'s signed in';

  @override
  String get accountSeeAll => 'See all';

  @override
  String get accountSend => 'Send';

  @override
  String get accountSendTo => 'Send to';

  @override
  String get accountSetUp => 'Set up';

  @override
  String accountSetUpAgo(String ago) {
    return 'set up $ago';
  }

  @override
  String get accountSetUpFromAccount => 'Set up from your account';

  @override
  String get accountSetUpHere => 'Set up here';

  @override
  String get accountSetupChecksum => 'Download didn\'t match its checksum';

  @override
  String get accountSetupCouldntRemove => 'Couldn\'t remove it';

  @override
  String get accountSetupEmpty =>
      'Nothing from your account yet. Repos, extensions, plugins, add-ons and servers you set up on your other devices show here once they sync.';

  @override
  String accountSetupFailedCount(int count) {
    return '$count failed';
  }

  @override
  String get accountSetupFooter =>
      'What this device can\'t run stays in your account for your other devices.';

  @override
  String accountSetupNeedYou(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count need you',
      one: '1 needs you',
    );
    return '$_temp0';
  }

  @override
  String get accountSetupNoLongerInRepo => 'It is no longer in its repo';

  @override
  String accountSetupNotice(int ready, int total) {
    return 'Set up $ready of $total from your account';
  }

  @override
  String accountSetupReadyOf(int ready, int total) {
    return '$ready of $total set up';
  }

  @override
  String get accountSetupRepoInvalid => 'The repo address is not valid';

  @override
  String get accountSetupUnsupported =>
      'This version of Yorin can\'t set it up yet';

  @override
  String get accountShareActivity => 'Share activity';

  @override
  String get accountShareActivitySubtitle =>
      'Friends see titles you add to your library';

  @override
  String get accountShareWhatImPlaying =>
      'Share what I’m playing with my devices';

  @override
  String get accountSharing => 'Sharing';

  @override
  String accountShouldShowPair(String pair) {
    return 'It should show $pair. If it doesn\'t, remove it in Devices.';
  }

  @override
  String get accountShowCodeInstructions =>
      'On a phone that\'s signed in to Yorin, open Settings › Yorin account › Approve a sign-in and scan this code.';

  @override
  String get accountShowNewCode => 'Show a new code';

  @override
  String get accountShowWhatOthersPlay =>
      'Show what my other devices are playing';

  @override
  String get accountSignIn => 'Sign in';

  @override
  String get accountSignInAnotherPhone => 'Sign in with another phone';

  @override
  String get accountSignInCode => 'Sign-in code';

  @override
  String get accountSignInFooter =>
      'Your name and picture come from Google or Discord; you can change the name. Already have a library here? It\'s merged with your account\'s, never replaced.';

  @override
  String get accountSignInNewDevice => 'Sign in on a new device?';

  @override
  String accountSignInNewDeviceMessage(String name) {
    return 'It gets full access to your Yorin account as $name. Only approve a code you just opened on your own device.';
  }

  @override
  String get accountSignInPageCouldntOpen => 'The sign-in page couldn\'t open.';

  @override
  String get accountSignInToSync => 'Sign in to sync your library';

  @override
  String get accountSignInWithPhone => 'Sign in with a phone';

  @override
  String get accountSignOut => 'Sign out';

  @override
  String get accountSignOutFooter =>
      'Signing out keeps your library on this device.';

  @override
  String get accountSignOutMessage =>
      'Your library stays on this device. Sign in again any time to keep syncing.';

  @override
  String get accountSignOutTitle => 'Sign out of your Yorin account?';

  @override
  String get accountSignedIn => 'Signed in';

  @override
  String accountSignedInOn(String device) {
    return 'Signed in on $device';
  }

  @override
  String get accountSignedOutError =>
      'You were signed out. Sign in again to keep syncing.';

  @override
  String get accountSkipped => 'Skipped';

  @override
  String get accountSkippedFooter =>
      'Only on this device. Your other devices still set these up.';

  @override
  String get accountSomeone => 'Someone';

  @override
  String get accountSomethingWentWrong => 'Something went wrong';

  @override
  String accountSourceNotInstalled(String source) {
    return '$source isn’t installed here';
  }

  @override
  String accountSourceNotInstalledPick(String source, String time) {
    return '$source isn’t installed here. Pick where to continue from $time.';
  }

  @override
  String get accountSourcesAndExtensions => 'Sources and extensions';

  @override
  String get accountSourcesSubtitle =>
      'Repos, extensions, plugins, add-ons, servers and source settings. Sign-ins and keys stay on each device.';

  @override
  String get accountSpotlight => 'Spotlight';

  @override
  String get accountSpotlightSubtitle =>
      'Find library manga from Home Screen search';

  @override
  String get accountStatCategories => 'categories';

  @override
  String get accountStatInLibrary => 'in library';

  @override
  String get accountStatReadWatched => 'read & watched';

  @override
  String get accountStillWorks => 'Everything still works on this device.';

  @override
  String get accountStopSyncing => 'Stop syncing';

  @override
  String get accountStopSyncingFooter =>
      'Your library stays on this device and the folder keeps the other devices\' files.';

  @override
  String get accountStopSyncingThisDevice => 'Stop syncing this device?';

  @override
  String get accountSyncAutomatic => 'Automatic';

  @override
  String get accountSyncAutomaticDetail =>
      'When opening and leaving the app, while reading and after each chapter.';

  @override
  String accountSyncChangesFrom(int changes, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      changes,
      locale: localeName,
      other: '$changes changes',
      one: '1 change',
    );
    String _temp1 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count other devices',
      one: '1 other device',
    );
    return '$_temp0 from $_temp1';
  }

  @override
  String get accountSyncDaily => 'Once a day';

  @override
  String get accountSyncDailyDetail =>
      'At most once every 24 hours, when the app opens, closes or wakes in the background.';

  @override
  String get accountSyncFolder => 'Sync folder';

  @override
  String get accountSyncFolderGone => 'The sync folder is not there any more.';

  @override
  String get accountSyncIsOff => 'Sync is off';

  @override
  String get accountSyncManual => 'Manual';

  @override
  String get accountSyncManualDetail =>
      'Only when you tap Sync now. Reading positions are still kept on this device.';

  @override
  String get accountSyncNow => 'Sync now';

  @override
  String get accountSyncOnceToSee => 'Sync once to see your other devices.';

  @override
  String get accountSyncPickFolder =>
      'Pick a folder in iCloud Drive (or any shared folder) to keep your library, reading progress and categories the same on all your devices.';

  @override
  String get accountSyncPickupFooter =>
      'Other devices pick up changes once the folder\'s files reach them. In iCloud Drive that usually takes seconds to a few minutes.';

  @override
  String get accountSyncStillStarting =>
      'Yorin is still starting. Try again in a moment.';

  @override
  String get accountSyncTitle => 'Sync';

  @override
  String get accountSyncUnavailable => 'Sync isn\'t available for this account';

  @override
  String accountSyncUpToDate(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Up to date with $count other devices',
      one: 'Up to date with 1 other device',
    );
    return '$_temp0';
  }

  @override
  String get accountSyncYourLibraryBeta => 'Sync your library (beta)';

  @override
  String accountSyncedAgo(String ago) {
    return 'Synced $ago';
  }

  @override
  String get accountSyncedCovers => 'Custom covers';

  @override
  String get accountSyncedEdits => 'Edited titles and details';

  @override
  String get accountSyncedHistory => 'History and reading time';

  @override
  String get accountSyncedLibrary =>
      'Library, categories, their order and sort, and date added';

  @override
  String get accountSyncedRead => 'Read, bookmarked and last page per chapter';

  @override
  String get accountSyncedReaderSettings =>
      'Per-series reader and chapter list settings';

  @override
  String get accountSyncedSettings =>
      'Theme, reader, library, browse and update settings';

  @override
  String get accountSyncedStays =>
      'Stay on each device: downloads, backup and download folders, brightness, filters, security';

  @override
  String get accountSyncedTrackers =>
      'Tracker entries (logins stay on each device)';

  @override
  String get accountSyncing => 'Syncing…';

  @override
  String get accountTheSource => 'The source';

  @override
  String get accountThisChapter => 'this chapter';

  @override
  String get accountThisDevice => 'This device';

  @override
  String get accountThisDeviceFooter =>
      'How this device shows on your others. The two builds on one device sync as two devices.';

  @override
  String get accountThisSource => 'This source';

  @override
  String get accountTurnOnShareActivity =>
      'Turn on Share activity in Yorin account for friends to see yours.';

  @override
  String get accountUnavailableFooter =>
      'Items this device can\'t run stay in your account, so your other devices keep them.';

  @override
  String get accountUnavailableInBuild =>
      'Yorin account isn\'t available in this build';

  @override
  String get accountUpToDate => 'up to date';

  @override
  String get accountUpToDateCap => 'Up to date';

  @override
  String get accountWaitingForThem => 'Waiting for them';

  @override
  String get accountWantsToBeFriends => 'Wants to be friends';

  @override
  String accountWatchHereFrom(String time) {
    return 'Watch here from $time';
  }

  @override
  String accountWatchingNow(String title) {
    return 'Watching now · $title';
  }

  @override
  String accountWeeksAgo(int count) {
    return '$count weeks ago';
  }

  @override
  String get accountWhatSyncs => 'What syncs';

  @override
  String accountWithOtherDevices(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'with $count other devices',
      one: 'with 1 other device',
    );
    return '$_temp0';
  }

  @override
  String accountYearsAgo(int count) {
    return '$count years ago';
  }

  @override
  String get accountYesterday => 'yesterday';

  @override
  String get accountYorinAccount => 'Yorin account';

  @override
  String get accountYorinAccountBeta => 'Yorin account (beta)';

  @override
  String get accountYorinAccountFooter =>
      'Optional. Yorin works fully without an account. Signing in keeps your library, progress and categories safe and the same on all your devices. Tracker logins, add-on links and downloads stay on this device.';

  @override
  String get accountYorinAccountSubtitle => 'Cloud backup and sync, friends';

  @override
  String get accountYou => 'You';

  @override
  String get accountYourCode => 'Your code';

  @override
  String backupAutomaticFooter(String platform, String status) {
    String _temp0 = intl.Intl.selectLogic(platform, {
      'ios': 'iOS',
      'other': 'the system',
    });
    return 'Pick a folder in iCloud Drive to keep backups in iCloud and restore them on any device. Backups run when the app opens or closes once the interval has passed, and sometimes in the background when $_temp0 allows. $status';
  }

  @override
  String get backupAutomaticHeader => 'Automatic backups';

  @override
  String get backupAutomaticInterval => 'Automatic backups';

  @override
  String get backupBackUpNow => 'Back up now';

  @override
  String get backupBooksFooter =>
      'Books are kept with their reading position, tracking and sources. By default only chapters you have read or bookmarked are saved; the rest come back when a source is refreshed.';

  @override
  String get backupBooksHeader => 'Books';

  @override
  String get backupBooksInBackups => 'Books in backups';

  @override
  String get backupErrorsHeader => 'Errors';

  @override
  String get backupEveryNovelChapter => 'Every chapter of each novel';

  @override
  String get backupExport => 'Export a backup…';

  @override
  String get backupExportCsv => 'Export library as CSV';

  @override
  String get backupExportCsvAction => 'Export';

  @override
  String get backupExportCsvArtist => 'Artist';

  @override
  String get backupExportCsvAuthor => 'Author';

  @override
  String get backupExportCsvTitle => 'Export library';

  @override
  String get backupExportCsvTitleColumn => 'Title';

  @override
  String get backupExportFooter =>
      'Backups are .tachibk files, the format of TachiyomiJ2K and Mihon, so an Android library can be restored here and the other way round.';

  @override
  String backupHeroLastBackup(String time) {
    return 'Last backup $time';
  }

  @override
  String get backupHeroNoBackups => 'No backups yet';

  @override
  String backupHeroSavedOnDevice(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'iPad': 'iPad',
      'other': 'device',
    });
    return 'Saved on this $_temp0';
  }

  @override
  String backupHeroSavedTo(String folder) {
    return 'Saved to $folder';
  }

  @override
  String backupKeepCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Keep $count backups',
      one: 'Keep 1 backup',
    );
    return '$_temp0';
  }

  @override
  String get backupLastAutomaticFailed => 'Last automatic backup failed';

  @override
  String get backupLocation => 'Location';

  @override
  String get backupMissingSourcesFooter =>
      'Install these extensions from Browse → Extensions to update and read their manga. Until then they show in your library with their saved details.';

  @override
  String get backupMissingSourcesHeader => 'Missing sources';

  @override
  String backupNoBackupsIn(String folder) {
    return 'No backups in $folder yet.';
  }

  @override
  String backupOnThisDevice(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'iPad': 'iPad',
      'other': 'device',
    });
    return 'On this $_temp0';
  }

  @override
  String get backupPaperbackCategories => 'Categories';

  @override
  String get backupPaperbackChapters => 'Chapters';

  @override
  String get backupPaperbackFind => 'Find';

  @override
  String get backupPaperbackFindAll => 'Find all on my sources';

  @override
  String get backupPaperbackMoved => 'moved to other sources';

  @override
  String backupPaperbackNotInstalled(String titles) {
    return '$titles · not installed';
  }

  @override
  String get backupPaperbackRead => 'Read';

  @override
  String get backupPaperbackRestoredMessage =>
      'Your titles, categories and reading progress are in your library.';

  @override
  String get backupPaperbackRestoredTitle => 'Restored from Paperback';

  @override
  String backupPaperbackSameName(String titles, String source) {
    return '$titles · Same name as $source';
  }

  @override
  String get backupPaperbackSourcesFooter =>
      'Paperback extensions don\'t run in Yorin. Titles show in your library with their saved details and progress. Find moves each one to a Yorin source by title and keeps what you read.';

  @override
  String backupPaperbackSourcesHeader(int count) {
    return 'SOURCES TO CONNECT · $count';
  }

  @override
  String backupPaperbackTitleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count titles',
      one: '1 title',
    );
    return '$_temp0';
  }

  @override
  String get backupPaperbackTitles => 'Titles';

  @override
  String get backupPartsAppSettings => 'App settings';

  @override
  String get backupPartsBooks => 'Books';

  @override
  String get backupPartsCategories => 'Categories';

  @override
  String get backupPartsChapters => 'Chapters';

  @override
  String get backupPartsCreate => 'Create';

  @override
  String get backupPartsCreateTitle => 'Create backup';

  @override
  String get backupPartsEntries => 'Library entries';

  @override
  String get backupPartsExtensionStores => 'Extension stores';

  @override
  String get backupPartsHistory => 'History';

  @override
  String get backupPartsLibraryHeader => 'Library';

  @override
  String get backupPartsReadEntries => 'All read entries';

  @override
  String get backupPartsRestore => 'Restore';

  @override
  String get backupPartsRestoreTitle => 'Restore backup';

  @override
  String get backupPartsSettingsHeader => 'Settings';

  @override
  String get backupPartsSourceSettings => 'Source settings';

  @override
  String get backupPartsTracking => 'Tracking';

  @override
  String get backupRestoreBooks => 'Restore books';

  @override
  String get backupRestoreFooter =>
      'Yorin and Mihon-style backups (.tachibk, .proto.gz) and Paperback backups (.pas4). Restoring adds to your library; nothing is removed.';

  @override
  String get backupRestoreFromFile => 'Restore from another file…';

  @override
  String get backupRestoreHeader => 'Restore';

  @override
  String get backupRestoredBooks => 'Books';

  @override
  String get backupRestoredHeader => 'Restored';

  @override
  String get backupRestoredManga => 'Manga';

  @override
  String get backupRestoredNewCategories => 'New categories';

  @override
  String get backupRestoredNewChapters => 'New chapters';

  @override
  String get backupRestoredNewNovelChapters => 'New novel chapters';

  @override
  String backupSourceFallback(String id) {
    return 'Source $id';
  }

  @override
  String backupStatusLast(String time) {
    return 'Last backup $time.';
  }

  @override
  String backupStatusNextAt(String time) {
    return 'Next one $time.';
  }

  @override
  String get backupStatusNextOnOpen =>
      'Next one when the app is next opened or closed.';

  @override
  String get backupStatusNone => 'No automatic backup yet.';

  @override
  String get backupStorageLocation => 'Storage location';

  @override
  String get backupStorageLocationInfo =>
      'Downloads and local series found in this folder are copied into the app, and automatic backups are copied to it. Nothing already in the folder is changed or deleted.';

  @override
  String get backupStorageLocationNone => 'No storage location set';

  @override
  String get backupStorageLocationOnboarding =>
      'Downloads, backups and local series';

  @override
  String get backupStorageNoPicker => 'No file picker app found';

  @override
  String get backupTitle => 'Backup and restore';

  @override
  String backupUseSyncFolder(String folder) {
    return 'Use the sync folder ($folder)';
  }

  @override
  String backupUseThisDevice(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'iPad': 'iPad',
      'other': 'device',
    });
    return 'Use this $_temp0 instead';
  }

  @override
  String get backupWorking => 'Working…';

  @override
  String get browseAStremioAddon => 'A STREMIO ADD-ON';

  @override
  String get browseAbout => 'About';

  @override
  String browseAccountSourcesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources in your Yorin account',
    );
    return '$_temp0';
  }

  @override
  String get browseActionAddLink => 'Add link';

  @override
  String get browseActionOpenSite => 'Open site';

  @override
  String get browseActionRetry => 'Retry';

  @override
  String get browseActionSignIn => 'Sign in';

  @override
  String get browseActionTrust => 'Trust';

  @override
  String get browseActionUpdate => 'Update';

  @override
  String get browseAdd => 'Add';

  @override
  String get browseAddAddon => 'Add add-on';

  @override
  String get browseAddAnAddon => 'Add an add-on';

  @override
  String get browseAddAnyway => 'Add anyway';

  @override
  String get browseAddHint =>
      'One box for everything: repos, add-ons, plugin lists and servers. Yorin works out what the link is.';

  @override
  String get browseAddLanguage => 'Add a language';

  @override
  String get browseAddPlaceholder => 'Search, or paste any link';

  @override
  String get browseAddPluginsOrCatalog => 'Add plugins or a catalog';

  @override
  String get browseAddRepo => 'Add repo';

  @override
  String browseAddRepoAndInstall(int count) {
    return 'Add repo and install $count';
  }

  @override
  String browseAddRepoAndSetUp(int count) {
    return 'Add repo and set up $count';
  }

  @override
  String get browseAddRepository => 'Add repository';

  @override
  String get browseAddShelf => 'Add shelf';

  @override
  String get browseAddSources => 'Add sources';

  @override
  String get browseAddTitle => 'Add';

  @override
  String get browseAddToLibrary => 'Add to library';

  @override
  String browseAddedDeviceRepo(String name, int count, String mode) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'anime': 'Anime',
      'other': 'Manga',
    });
    return 'Added $name ($count extensions). Install its extensions from Extension repositories under $_temp0 in Settings › Sources.';
  }

  @override
  String browseAddedFromOwnPage(String kinds) {
    return '$kinds are added from their own page in Settings › Sources.';
  }

  @override
  String get browseAddedInstallFromList =>
      'Added. Install its extensions from its list.';

  @override
  String browseAddedInstallOnServer(String server) {
    return 'Added. Install its extensions on $server\'s page.';
  }

  @override
  String browseAddedName(String name) {
    return 'Added $name';
  }

  @override
  String get browseAddedToLibrary => 'Added to library';

  @override
  String browseAddedToYourLibrary(String name) {
    return 'Added $name to your library';
  }

  @override
  String get browseAdding => 'Adding…';

  @override
  String get browseAddingAddsThese => 'Adding the repository adds these too.';

  @override
  String get browseAddon => 'Add-on';

  @override
  String get browseAddonNeedsSetup =>
      'This add-on needs setting up on its site first';

  @override
  String browseAddonOn(String name) {
    return '$name on';
  }

  @override
  String get browseAddonOrder => 'Add-on order';

  @override
  String get browseAddonOrderFooter =>
      'Streams are listed in this order. Drag to change it.';

  @override
  String get browseAddonRemoved => 'Add-on removed';

  @override
  String get browseAddonSettings => 'Add-on settings';

  @override
  String browseAddonTypes(String types) {
    return 'Add-on · $types';
  }

  @override
  String get browseAddons => 'Add-ons';

  @override
  String get browseAddonsAdded => 'Add-ons added';

  @override
  String browseAddonsCount(int count) {
    return 'Add-ons ($count)';
  }

  @override
  String browseAddonsSkippedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count skipped: Cinemeta and ones you have',
    );
    return '$_temp0';
  }

  @override
  String get browseAdultContent => 'Adult content';

  @override
  String browseAffectedSeries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count affected series',
      one: '1 affected series',
    );
    return '$_temp0';
  }

  @override
  String get browseAidokuUnsupported =>
      'Aidoku sources don\'t run in this version of Yorin yet. Add a Yorin extension repository, or connect a Suwayomi or Yorin server to read these sources.';

  @override
  String browseAllCount(int count) {
    return 'All $count';
  }

  @override
  String get browseAllEnabledSources => 'All enabled sources';

  @override
  String get browseAllLanguages => 'All languages';

  @override
  String browseAllSettings(int count) {
    return 'All $count settings';
  }

  @override
  String get browseAllSources => 'All sources';

  @override
  String get browseAllSourcesAnswering => 'All sources answering';

  @override
  String browseAlreadyAddedInstalled(int count) {
    return 'Already added · $count installed. Pick more below.';
  }

  @override
  String get browseAlreadyAddedPick =>
      'Already added. Pick what to install below.';

  @override
  String get browseAlreadyInLibrary => 'Already in library';

  @override
  String get browseAlreadyInLibrarySubtitle =>
      'Kept where they were, progress merged';

  @override
  String browseAlsoIn(String tab) {
    return 'Also in $tab';
  }

  @override
  String browseAlsoRemoveSources(String names) {
    return 'Also remove its installed sources ($names)?';
  }

  @override
  String get browseAnd => 'and';

  @override
  String browseAndMore(String names, int count) {
    return '$names and $count more';
  }

  @override
  String get browseAndroidRepoHere =>
      'This is a repository of Android extensions. They run on Android, or through a Suwayomi server here.';

  @override
  String get browseAnime => 'Anime';

  @override
  String get browseAniyomiExtensions => 'Aniyomi extensions';

  @override
  String browseAniyomiOnDevice(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'other': 'device',
    });
    return 'An Aniyomi extension on this $_temp0. Turn it off or remove it in Settings › Extensions.';
  }

  @override
  String get browseAny => 'Any';

  @override
  String get browseAnyGenre => 'Any genre';

  @override
  String get browseAppInfo => 'App info';

  @override
  String get browseBackToList => 'Back to list';

  @override
  String get browseBadAddonLink =>
      'That doesn\'t look like an add-on link. Paste the link that ends in manifest.json.';

  @override
  String get browseBadgeAnime => 'ANIME';

  @override
  String get browseBadgeManga => 'MANGA';

  @override
  String get browseBadgeMoviesTV => 'MOVIES & TV';

  @override
  String get browseBadgeNew => 'NEW';

  @override
  String get browseBadgeNovel => 'NOVEL';

  @override
  String get browseBadgePlugin => 'PLUGIN';

  @override
  String get browseBadgePopular => 'POPULAR';

  @override
  String browseBadgeSource(String kind) {
    return '$kind source';
  }

  @override
  String get browseBadgeUnverified => 'UNVERIFIED';

  @override
  String get browseBatchSelectAll => 'Select all';

  @override
  String get browseBatchStop => 'Stop';

  @override
  String get browseBetaBadge => 'BETA';

  @override
  String get browseBetaLabel => 'beta';

  @override
  String browseBetaSomeDontWork(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'other': 'this device',
    });
    return 'Beta: some extensions don\'t work on $_temp0 yet. Your library and reading progress are never affected.';
  }

  @override
  String get browseBlurbAnime =>
      'Aniyomi and Zangetsu style repositories, plus Stremio, Nuvio and SkyStream add-ons that carry anime.';

  @override
  String get browseBlurbBooks =>
      'LNReader plugins for web and light novels; OPDS catalogs for your own books.';

  @override
  String get browseBlurbManga =>
      'Repositories list sources you can install. A server runs sources for you.';

  @override
  String get browseBlurbMoviesTV =>
      'Films and series come from add-ons. Turning one off here turns it off in Anime too.';

  @override
  String get browseBookServersSignIn =>
      'Book servers need their own sign-in details next.';

  @override
  String get browseBooks => 'Books';

  @override
  String get browseBuiltIn => 'Built in';

  @override
  String get browseCantBeLoaded => 'Can\'t be loaded';

  @override
  String get browseCantBePlaced => 'Can’t be placed';

  @override
  String get browseCantBeUndone =>
      'This can\'t be undone, but you can add it again later.';

  @override
  String get browseCarryCategories => 'Categories';

  @override
  String get browseCarryChapters => 'Chapters';

  @override
  String get browseCarryOver => 'Carry over';

  @override
  String get browseCarryTracking => 'Tracking';

  @override
  String get browseChange => 'Change';

  @override
  String get browseChangeSearchedSources =>
      'Change which sources are searched in Settings → Browse.';

  @override
  String browseChapterSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
      one: '1 chapter',
    );
    return '$_temp0';
  }

  @override
  String browseChapterSummaryLatest(int count, String latest) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
      one: '1 chapter',
    );
    return '$_temp0 · latest $latest';
  }

  @override
  String browseChaptersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
    );
    return '$_temp0';
  }

  @override
  String get browseChaptersUnavailable => 'Chapters unavailable';

  @override
  String get browseCheck => 'Check';

  @override
  String get browseCheckAll => 'Check all';

  @override
  String get browseCheckNow => 'Check now';

  @override
  String get browseCheckSpelling => 'Check the spelling or try a new search.';

  @override
  String get browseCheckingRuntime => 'Checking the extension runtime…';

  @override
  String get browseChipAll => 'All';

  @override
  String get browseChipHasResults => 'Has results';

  @override
  String get browseChipPinned => 'Pinned';

  @override
  String get browseCinemetaSkipped => 'Cinemeta and ones you have are skipped';

  @override
  String get browseClear => 'Clear';

  @override
  String get browseClearCookies => 'Clear cookies';

  @override
  String get browseClearSearch => 'Clear search';

  @override
  String get browseClearSearchHistory => 'Clear search history';

  @override
  String get browseClearShort => 'Clear';

  @override
  String get browseCodeExpired => 'The code expired.';

  @override
  String browseCodeLabel(String code) {
    return 'Code $code';
  }

  @override
  String get browseCodeWorks10Min => 'The code works for 10 minutes.';

  @override
  String get browseConfigure => 'Configure';

  @override
  String get browseConfirmInBrowser => 'Confirm in browser';

  @override
  String get browseConnectYorinServer => 'Connect a Yorin server';

  @override
  String get browseContinue => 'Continue';

  @override
  String get browseContinueButton => 'Continue';

  @override
  String get browseContinueReading => 'Continue reading';

  @override
  String get browseCopy => 'Copy';

  @override
  String get browseCopyFromOtherDevices => 'Copy from your other devices';

  @override
  String get browseCopyUrl => 'Copy URL';

  @override
  String browseCouldNotAdd(String name) {
    return 'Couldn\'t add $name';
  }

  @override
  String browseCouldNotAddRepo(String error) {
    return 'Couldn\'t add that repository: $error';
  }

  @override
  String get browseCouldNotDownloadRuntime =>
      'Couldn\'t download the extension runtime';

  @override
  String browseCouldNotLoad(String title) {
    return 'Couldn\'t load $title';
  }

  @override
  String get browseCouldNotOpenSettings => 'Couldn\'t open the settings';

  @override
  String get browseCouldNotReach =>
      'Couldn\'t reach that link. Check the address and your connection.';

  @override
  String browseCouldNotReadRepo(String error) {
    return 'Couldn\'t read that repository: $error';
  }

  @override
  String browseCouldNotSave(String setting, String error) {
    return 'Couldn\'t save $setting: $error';
  }

  @override
  String browseCouldNotSearch(String error) {
    return 'Couldn\'t search — $error';
  }

  @override
  String get browseCouldNotSearchTitle => 'Couldn\'t search';

  @override
  String get browseCouldNotStartRuntime =>
      'Couldn\'t start the extension runtime';

  @override
  String get browseCouldntReadTitle => 'Couldn’t read this repo';

  @override
  String browseCountAddOns(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count add-ons',
      one: '1 add-on',
    );
    return '$_temp0';
  }

  @override
  String browseCountPlugins(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count plugins',
      one: '1 plugin',
    );
    return '$_temp0';
  }

  @override
  String browseCountProviders(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count providers',
      one: '1 provider',
    );
    return '$_temp0';
  }

  @override
  String browseCountSources(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources',
      one: '1 source',
    );
    return '$_temp0';
  }

  @override
  String get browseCountingChapters => 'Counting chapters…';

  @override
  String get browseCsAddFailed =>
      'The CloudStream add-on couldn\'t add this repository.';

  @override
  String get browseCsAddonName => 'CloudStream add-on';

  @override
  String browseCsBannerPaused(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count extensions are paused. Your library and progress are kept.',
      one: '1 extension is paused. Your library and progress are kept.',
    );
    return '$_temp0';
  }

  @override
  String get browseCsBannerTitle => 'CloudStream add-on not installed';

  @override
  String browseCsExtensions(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count extensions',
      one: '1 extension',
    );
    return '$_temp0';
  }

  @override
  String browseCsFailedLine(String reason) {
    return 'Couldn\'t load: $reason';
  }

  @override
  String get browseCsInstall => 'Install add-on';

  @override
  String get browseCsInstallAction => 'Install';

  @override
  String get browseCsInstallFailed =>
      'The add-on couldn\'t be installed. Check your connection and try again.';

  @override
  String get browseCsInstallFailedBlocked =>
      'Android is blocking installs from Yorin. Allow \"Install unknown apps\" for Yorin, then try again.';

  @override
  String get browseCsInstallFailedCancelled =>
      'The install was cancelled. Tap Install to try again.';

  @override
  String get browseCsInstallFailedConflict =>
      'A CloudStream add-on signed with a different key is already installed. Remove the old CloudStream add-on first, then try again.';

  @override
  String get browseCsInstallFailedOther =>
      'The add-on couldn\'t be installed. Try again.';

  @override
  String get browseCsInstallFailedSignature =>
      'This add-on isn\'t signed by Yorin, so it can\'t be installed. Update Yorin or try again later.';

  @override
  String get browseCsInstallOpenSettings => 'Open settings';

  @override
  String get browseCsInstallRemoveOld => 'Remove old add-on';

  @override
  String get browseCsInstallingAddon => 'Installing the add-on…';

  @override
  String get browseCsManagedLong =>
      'Managed by the CloudStream add-on. Install or remove extensions on the repository\'s page.';

  @override
  String get browseCsNotNow => 'Not now';

  @override
  String get browseCsOpenSource =>
      'Open source (GPL-3.0) · Not affiliated with CloudStream';

  @override
  String get browseCsPausedLong =>
      'The CloudStream add-on isn\'t installed, so this add-on is paused. Your library and progress are kept.';

  @override
  String get browseCsRemoveExtension => 'Remove extension';

  @override
  String get browseCsRemoveMessage =>
      'Its extensions are removed from the CloudStream add-on and their add-ons go.';

  @override
  String get browseCsRepoAway =>
      'The CloudStream add-on isn\'t answering. Extensions are paused until it is back.';

  @override
  String get browseCsRepoHint =>
      'Installed extensions show up as add-ons under Movies & TV and Anime. Long-press one to remove it; ⋮ has Update all and Remove repository.';

  @override
  String get browseCsRepoRunsIn => 'Runs in the CloudStream add-on';

  @override
  String get browseCsSettings => 'Extension settings';

  @override
  String get browseCsSheetBody =>
      'They\'re Android code made for the CloudStream app. A small free add-on runs them for Yorin, apart from your library and accounts.';

  @override
  String get browseCsSheetBodyTv =>
      'A small free add-on runs them for Yorin. Android will ask you to install it.';

  @override
  String get browseCsSheetTitle =>
      'CloudStream extensions need the CloudStream add-on';

  @override
  String get browseCsStepAdded =>
      'The repository is added. Pick the extensions you want on its page.';

  @override
  String get browseCsStepDownload =>
      'Yorin downloads the add-on (about 20 MB) and Android asks you to install it.';

  @override
  String get browseCsUpdate => 'Update add-on';

  @override
  String get browseCsUpdateAll => 'Update all';

  @override
  String get browseCsUpdateBody =>
      'Yorin needs a newer CloudStream add-on to run these extensions. Update it to continue.';

  @override
  String browseCsUpdateDone(String version) {
    return 'CloudStream add-on updated to $version';
  }

  @override
  String get browseCsUpdateTitle => 'Update the CloudStream add-on';

  @override
  String get browseCsViaAddon => 'via CloudStream add-on';

  @override
  String browseCurrentChapters(String chapters) {
    return 'Current: $chapters';
  }

  @override
  String get browseCustomizeBrowse => 'Customize Browse';

  @override
  String get browseDeleteOldDownloads => 'Delete downloads of the old entries';

  @override
  String get browseDeselectAll => 'Deselect all';

  @override
  String get browseDetails => 'Details';

  @override
  String get browseDetailsAndRemove => 'Details and remove…';

  @override
  String browseDidNotAnswer(String sources) {
    return '$sources didn\'t answer.';
  }

  @override
  String get browseDisableAll => 'Disable all';

  @override
  String get browseDisconnect => 'Disconnect';

  @override
  String get browseDisconnectStremio => 'Disconnect Stremio?';

  @override
  String get browseDismiss => 'Dismiss';

  @override
  String get browseDoesntRunHere => 'Doesn\'t run on this device';

  @override
  String get browseDotAmber => 'Source having problems';

  @override
  String get browseDotGreen => 'Source healthy';

  @override
  String get browseDotRed => 'Source failing';

  @override
  String get browseDownloadCarriesOn =>
      'You can leave this page. The download carries on while Yorin is open.';

  @override
  String browseDownloadProgress(int received, int total) {
    return '$received of $total MB';
  }

  @override
  String get browseDownloadRuntime => 'Download the runtime';

  @override
  String get browseDownloadRuntimeAgain => 'Download the runtime again';

  @override
  String browseDownloadingPercent(int percent) {
    return 'Downloading, $percent percent';
  }

  @override
  String get browseDownloadingRuntime => 'Downloading the extension runtime…';

  @override
  String browseDownloadsAbout(String size) {
    return 'Turning it on downloads about $size.';
  }

  @override
  String get browseDownloadsRuntime => 'Turning it on downloads the runtime.';

  @override
  String get browseDragToReorder =>
      'Drag to reorder. Hidden rows stay off until you switch them back on.';

  @override
  String browseDuplicateHeader(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'You have entries in your library with the same name',
      one: 'You have an entry in your library with the same name',
    );
    return '$_temp0';
  }

  @override
  String get browseDuplicateTitle => 'Already in library?';

  @override
  String get browseEdit => 'Edit';

  @override
  String get browseEditDiscover => 'Edit Discover';

  @override
  String get browseEditLink => 'Edit link';

  @override
  String get browseEditSources => 'Sources';

  @override
  String get browseEmptyAddPluginRepo => 'Add a plugin repository or catalog';

  @override
  String get browseEmptyAddRepoOrAddOn => 'Add a repository or add-on';

  @override
  String get browseEmptyAddRepoOrServer => 'Add a repository or server';

  @override
  String browseEmptyCardMessage(String mode) {
    return 'Paste its link. Yorin works out what it is and shows the $mode sources in it, ready to install.';
  }

  @override
  String get browseEmptyMessage =>
      'Yorin comes without sources. Add one link, then install what you want from the list that appears here.';

  @override
  String browseEmptyTitle(String mode) {
    return 'No $mode sources yet';
  }

  @override
  String get browseEnableAll => 'Enable all';

  @override
  String get browseEnabled => 'Enabled';

  @override
  String browseEngineRepository(String engine) {
    return '$engine repository';
  }

  @override
  String get browseEpisodesMarkedWatched => 'Episodes marked watched';

  @override
  String get browseEpisodesWatched => 'Episodes watched';

  @override
  String get browseErrCloudflare => 'Cloudflare check';

  @override
  String browseErrHttp(int code) {
    return 'HTTP $code';
  }

  @override
  String get browseErrNetwork => 'Network error';

  @override
  String get browseErrOther => 'Error';

  @override
  String get browseErrParse => 'Parse or script error';

  @override
  String get browseErrTimeout => 'Timed out';

  @override
  String browseErrorSummary(String error, String operation) {
    return '$error · $operation';
  }

  @override
  String get browseExtensionNotInstalled => 'The extension is not installed.';

  @override
  String browseExtensionSettingsFooter(String source, String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'other': 'device',
    });
    return 'These settings belong to $source and are kept by the extension on this $_temp0.';
  }

  @override
  String browseExtensionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count extensions',
      one: '1 extension',
    );
    return '$_temp0';
  }

  @override
  String get browseExtensionsLabel => 'Extensions';

  @override
  String get browseExtensionsPaused => 'Extensions on this iPhone are paused';

  @override
  String browseExtensionsPausedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count extensions are paused until it starts. Your library and progress are safe.',
      one: '1 extension is paused until it starts. Your library and progress are safe.',
    );
    return '$_temp0';
  }

  @override
  String get browseFailed => 'Failed';

  @override
  String get browseFileChanged => 'The file changed since install';

  @override
  String get browseFilter => 'Filter';

  @override
  String get browseFilterExcluded => 'Excluded';

  @override
  String get browseFilterIgnored => 'Ignored';

  @override
  String get browseFilterIncluded => 'Included';

  @override
  String get browseFilterReset => 'Reset';

  @override
  String get browseFilterSources => 'Filter sources';

  @override
  String get browseFilterTitle => 'Filter';

  @override
  String get browseFiltersButton => 'Filters';

  @override
  String get browseFindMatches => 'Find matches';

  @override
  String get browseFindOnAnother => 'Find on another source';

  @override
  String browseFindSeriesOnSources(int series, String sources) {
    String _temp0 = intl.Intl.pluralLogic(
      series,
      locale: localeName,
      other: 'Find $series series on $sources',
      one: 'Find 1 series on $sources',
    );
    return '$_temp0';
  }

  @override
  String get browseFirstOfMine => 'First of mine';

  @override
  String get browseFoldsLanguage => 'Folds this language';

  @override
  String get browseFooterRepoManga =>
      'Removing a repository can also remove the sources installed from it.';

  @override
  String get browseFooterRepoMedia =>
      'Media repositories are shared by Anime and Movies & TV.';

  @override
  String get browseFooterServersManga =>
      'Removing a server removes its sources from your lists. Library titles stay.';

  @override
  String get browseFooterShared => 'Shared by Anime and Movies & TV.';

  @override
  String get browseForEveryType => 'For every type';

  @override
  String get browseFormatAidokuList => 'Aidoku list';

  @override
  String get browseFormatAniyomiRepo => 'Aniyomi repo';

  @override
  String get browseFormatBookRepo => 'Book plugin repo';

  @override
  String get browseFormatMangaRepo => 'Manga repo';

  @override
  String get browseFormatMediaRepo => 'Anime and movie repo';

  @override
  String get browseFormatMihonRepo => 'Mihon repo';

  @override
  String get browseFormatNuvioRepo => 'Nuvio repo';

  @override
  String get browseFormatRepo => 'Repo';

  @override
  String get browseFormatSkyStreamRepo => 'SkyStream repo';

  @override
  String get browseFoundInStremio => 'Found in your Stremio library';

  @override
  String browseFoundOf(int found, int total) {
    return 'Found $found of $total';
  }

  @override
  String browseFromRepo(String repository) {
    return 'from $repository';
  }

  @override
  String browseFromRepository(String repository) {
    return 'From $repository';
  }

  @override
  String get browseGetMoreMangaSubtitle =>
      'Manga sources from your repositories';

  @override
  String browseGetMoreSubtitle(String mode) {
    return '$mode sources from your repositories';
  }

  @override
  String get browseGetMoreTitle => 'Get more';

  @override
  String get browseGlobalNoSources => 'No sources to search';

  @override
  String get browseGlobalNoSourcesInstall =>
      'Install sources, or enable their languages in Settings → Browse.';

  @override
  String get browseGlobalNoSourcesPinned =>
      'Pin sources in Browse, or search all sources.';

  @override
  String get browseGlobalSearchTitle => 'Global search';

  @override
  String get browseGroupAddOns => 'ADD-ONS';

  @override
  String get browseGroupCatalogs => 'CATALOGS';

  @override
  String get browseGroupExtensionRepos => 'EXTENSION REPOSITORIES';

  @override
  String get browseGroupOurSources => 'Our sources';

  @override
  String get browseGroupPluginRepos => 'PLUGIN REPOSITORIES';

  @override
  String get browseGroupRepositories => 'REPOSITORIES';

  @override
  String get browseGroupServers => 'SERVERS';

  @override
  String get browseHealth => 'Health';

  @override
  String browseHealthAllButOne(int count) {
    return '$count installed · all working but 1';
  }

  @override
  String get browseHealthChecksOff =>
      'Daily checks are off (Settings → Library).';

  @override
  String get browseHealthChecksOn =>
      'Each source is checked once a day by fetching one of its series\' chapter lists.';

  @override
  String browseHealthInstalled(int count) {
    return '$count installed';
  }

  @override
  String browseHealthNeedLook(int count, int problems) {
    return '$count installed · $problems need a look';
  }

  @override
  String get browseHide => 'Hide';

  @override
  String get browseHideFromBrowse => 'Hide from Browse';

  @override
  String browseHideSection(String section) {
    return 'Hide $section';
  }

  @override
  String get browseHideShelf => 'Hide shelf';

  @override
  String get browseHideSources => 'Hide sources';

  @override
  String get browseHintManga =>
      'Paste an Aidoku source list (index.min.json) or a JavaScript extension repository (index.json).';

  @override
  String get browseHintMedia =>
      'Paste a media source repository (media.json or a Zangetsu index.json).';

  @override
  String get browseHintPlugins =>
      'Paste a Nuvio manifest.json, a SkyStream repo.json or a bundle of repositories.';

  @override
  String get browseIdsUnknown => 'Their ids aren’t ones Yorin knows';

  @override
  String get browseImport => 'Import';

  @override
  String get browseImportAgain => 'Import again';

  @override
  String get browseImportAgainLater =>
      'Import again later brings only what changed in Stremio since today.';

  @override
  String browseImportCopying(int current, int total) {
    return 'Copying $current of $total…';
  }

  @override
  String get browseImportFailed => 'Failed';

  @override
  String get browseImportFromFiles => 'Import from Files';

  @override
  String get browseImportFromStremio => 'Import from Stremio';

  @override
  String get browseImportFromStremioSubtitle =>
      'Library, watch progress and add-ons';

  @override
  String get browseImportOpenFailed => 'Couldn\'t open the files';

  @override
  String get browseImportSeries => 'Series';

  @override
  String get browseImportSeriesFolders => 'Series folders';

  @override
  String get browseImportSeriesFoldersFooter =>
      'Each folder becomes a series under its own name.';

  @override
  String get browseImportSeriesFooter =>
      'These are added as chapters of one series. An existing series with this name gets them added.';

  @override
  String get browseImportSeriesName => 'Series name';

  @override
  String get browseImportSkipped => 'Skipped';

  @override
  String get browseImportSkippedFooter =>
      'Only CBZ and ZIP archives, folders of images and images can be imported.';

  @override
  String get browseImportTitle => 'Import to local source';

  @override
  String browseImportedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Imported $count items',
      one: 'Imported 1 item',
    );
    return '$_temp0';
  }

  @override
  String get browseImportedFromStremio => 'Imported from Stremio';

  @override
  String get browseImportedSubtitle =>
      'Your titles, watched episodes and resume points are in your library.';

  @override
  String browseImportingOf(int shown, int total) {
    return 'Importing $shown of $total';
  }

  @override
  String browseImportingTitle(String title) {
    return 'Importing… $title';
  }

  @override
  String get browseInLibraryLower => 'in library';

  @override
  String get browseInProgress => 'In progress';

  @override
  String browseInYourLanguages(int count) {
    return 'In your languages · $count';
  }

  @override
  String get browseInYourLibrary => 'In your library';

  @override
  String get browseInclude => 'Include';

  @override
  String get browseIncognitoExtension => 'Incognito mode';

  @override
  String get browseIncognitoExtensionSubtitle =>
      'Pause reading history for extension';

  @override
  String get browseInstall => 'Install';

  @override
  String get browseInstallAddon => 'Install add-on';

  @override
  String get browseInstallAll => 'Install all';

  @override
  String browseInstallAllFrom(int count, String repository) {
    return 'Install all $count from $repository';
  }

  @override
  String browseInstallAllInLanguages(int count) {
    return 'Install all in your languages ($count)';
  }

  @override
  String browseInstallAllLanguage(String language, int count) {
    return 'Install all $language ($count)';
  }

  @override
  String browseInstallCount(int count) {
    return 'Install $count';
  }

  @override
  String get browseInstallPermissionWarning =>
      'Permissions are needed to install extensions. Tap here to grant.';

  @override
  String get browseInstallUnverifiedMessage =>
      'This source comes from a repo Yorin doesn\'t check. Its script runs in its own sandbox, but only install sources you trust.';

  @override
  String get browseInstallUnverifiedSources => 'Install unverified sources?';

  @override
  String get browseInstallUnverifiedSourcesMessage =>
      'This repository isn\'t checked by Yorin. Its scripts run in their own sandbox, but only install sources you trust.';

  @override
  String get browseInstallUnverifiedTitle => 'Install an unverified source?';

  @override
  String get browseInstalled => 'Installed';

  @override
  String browseInstalledCount(int count) {
    return '$count installed';
  }

  @override
  String get browseInstalledExtensions => 'Installed extensions';

  @override
  String get browseInstalledFromFile => 'Installed from a file';

  @override
  String browseInstalledHeader(int count) {
    return 'INSTALLED · $count';
  }

  @override
  String get browseInstalledHeaderPlain => 'Installed';

  @override
  String browseInstalledOf(int installed, int total) {
    return '$installed of $total installed';
  }

  @override
  String browseInstalledOfWithUpdates(
    int installed,
    int total,
    String updates,
  ) {
    return '$installed of $total installed · $updates';
  }

  @override
  String browseInstalledSection(int count) {
    return 'Installed · $count';
  }

  @override
  String get browseInstalledStay =>
      'Installed sources stay, but stop getting updates.';

  @override
  String browseInstallingCount(int count) {
    return 'Installing $count…';
  }

  @override
  String get browseIntegrity => 'Integrity';

  @override
  String get browseJumpBackIn => 'Jump back in';

  @override
  String get browseKeepGoing => 'Keep going';

  @override
  String get browseKeepOpenNote =>
      'Keep Yorin open until it finishes. It goes on for a while in the background.';

  @override
  String get browseKeepsGoing => 'It keeps going while you use the app.';

  @override
  String get browseKindMovie => 'Movie';

  @override
  String get browseKindTVShow => 'TV show';

  @override
  String get browseLanguageAll => 'All';

  @override
  String browseLanguageChipCount(String language, int count) {
    return '$language $count';
  }

  @override
  String browseLanguageFor(String name) {
    return 'Language for $name';
  }

  @override
  String get browseLanguageMulti => 'Multi';

  @override
  String get browseLanguageOther => 'Other';

  @override
  String get browseLanguageSection => 'Languages';

  @override
  String get browseLanguages => 'Languages';

  @override
  String browseLanguagesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count languages',
      one: '$count language',
    );
    return '$_temp0';
  }

  @override
  String get browseLanguagesFooter =>
      'Get more, each repository and Browse list sources in your languages.';

  @override
  String browseLastCheck(String time) {
    return 'Last check $time.';
  }

  @override
  String browseLastImport(String day, String time) {
    return 'last import $day, $time';
  }

  @override
  String browseLastSuccess(String time) {
    return 'Last success $time';
  }

  @override
  String get browseLastUsedBadge => 'Last used';

  @override
  String get browseLatest => 'Latest';

  @override
  String browseLatestOn(String source) {
    return 'Latest on $source';
  }

  @override
  String get browseLatestUpdates => 'Latest updates';

  @override
  String browseLeftOut(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources that don\'t run on this device left out.',
      one: '1 source that don\'t run on this device left out.',
    );
    return '$_temp0';
  }

  @override
  String browseLeftOutIsAre(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources that don\'t run on this device are left out.',
      one: '1 source that don\'t run on this device is left out.',
    );
    return '$_temp0';
  }

  @override
  String get browseLibrary => 'Library';

  @override
  String browseLibrarySeries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count library series',
      one: '1 library series',
    );
    return '$_temp0';
  }

  @override
  String get browseLineCantReach => 'Can\'t reach it';

  @override
  String get browseLineCloudflare =>
      'Not loading · The site asked for a check. Open it once to pass.';

  @override
  String get browseLineFailingWeek => 'Failing for over a week';

  @override
  String get browseLineNeedsLink => 'Needs its private link on this device';

  @override
  String browseLineNotLoading(String reason) {
    return 'Not loading · $reason';
  }

  @override
  String get browseLineSignedOut => 'Signed out';

  @override
  String get browseLineSlow => 'Slow lately';

  @override
  String get browseLineStoppedAnswering => 'It stopped answering';

  @override
  String get browseLineUntrusted => 'Untrusted';

  @override
  String get browseLineUpdateReady => 'Update ready';

  @override
  String get browseLineWorking => 'Working';

  @override
  String get browseLinkAidokuList => 'Aidoku list';

  @override
  String get browseLinkAidokuListPlural => 'Aidoku lists';

  @override
  String get browseLinkJellyfinServer => 'Jellyfin server';

  @override
  String get browseLinkJellyfinServerPlural => 'Jellyfin servers';

  @override
  String get browseLinkMangaRepo => 'Manga repo';

  @override
  String get browseLinkMangaRepoPlural => 'Manga repos';

  @override
  String get browseLinkMediaRepo => 'Anime and movie repo';

  @override
  String get browseLinkMediaRepoPlural => 'Anime and movie repos';

  @override
  String get browseLinkNovelRepo => 'Book plugin repo';

  @override
  String get browseLinkNovelRepoPlural => 'Book plugin repos';

  @override
  String get browseLinkNuvioRepo => 'Nuvio repo';

  @override
  String get browseLinkNuvioRepoPlural => 'Nuvio repos';

  @override
  String get browseLinkOpdsServer => 'OPDS catalogue';

  @override
  String get browseLinkOpdsServerPlural => 'OPDS catalogues';

  @override
  String get browseLinkSkystreamRepo => 'SkyStream repo';

  @override
  String get browseLinkSkystreamRepoPlural => 'SkyStream repos';

  @override
  String get browseLinkStremioAddon => 'Stremio add-on';

  @override
  String get browseLinkStremioAddonPlural => 'Stremio add-ons';

  @override
  String get browseLinkSuwayomiServer => 'Suwayomi server';

  @override
  String get browseLinkSuwayomiServerPlural => 'Suwayomi servers';

  @override
  String get browseLinkUnknown => 'Link';

  @override
  String get browseLinkUnknownPlural => 'Links';

  @override
  String get browseLinkUnsupported => 'Extension repo';

  @override
  String get browseLinkUnsupportedPlural => 'Extension repos';

  @override
  String get browseLinksThatWork =>
      'Links that work: manga, anime, novel and plugin repos, Aidoku lists, Stremio add-ons, and Jellyfin, Emby, OPDS or Suwayomi servers.';

  @override
  String browseListPair(String first, String last) {
    return '$first and $last';
  }

  @override
  String get browseListingFiltered => 'Filtered';

  @override
  String get browseListingGrid => 'Grid';

  @override
  String get browseListingList => 'List';

  @override
  String get browseListingListings => 'Listings';

  @override
  String get browseListingPopular => 'Popular';

  @override
  String get browseLoading => 'Loading';

  @override
  String get browseLookOnSources => 'Look on these sources';

  @override
  String get browseLookOnSourcesFooter =>
      'Each series is searched on these sources from the top, and takes the first good title match.';

  @override
  String get browseManagedAddons => 'Add-ons & plugins';

  @override
  String get browseManagedByServer =>
      'This add-on is managed by the Yorin server. Remove the server to remove it.';

  @override
  String get browseManagedInstalled => 'Installed sources';

  @override
  String get browseManagedOtherSources => 'Other sources';

  @override
  String get browseManagedRepositories => 'Repositories';

  @override
  String get browseManagedServers => 'Servers & folders';

  @override
  String get browseManagedStremioAddons => 'Stremio add-ons';

  @override
  String get browseMatchEnabled => 'Match enabled sources';

  @override
  String get browseMatchPinned => 'Match pinned sources';

  @override
  String get browseMediaKind => 'Media';

  @override
  String get browseMenuCustomize => 'Customize Browse…';

  @override
  String get browseMenuManageSources => 'Manage sources';

  @override
  String get browseMenuMigration => 'Migration';

  @override
  String get browseMenuSchedule => 'Schedule';

  @override
  String get browseMenuSourceHealth => 'Source health';

  @override
  String browseMenuSourceHealthCount(int count) {
    return 'Source health ($count)';
  }

  @override
  String get browseMigrate => 'Migrate';

  @override
  String get browseMigrateCopyFooter =>
      'Copy keeps the old entries in your library next to the new ones.';

  @override
  String get browseMigrateFirst => 'Migrate library titles first';

  @override
  String get browseMigrateFooter =>
      'Migrate removes the old entry from your library; Copy keeps both.';

  @override
  String get browseMigrateFrom => 'From';

  @override
  String get browseMigrateLibraryTitles => 'Migrate library titles';

  @override
  String get browseMigrateReplaceFooter =>
      'Migrate removes the old entries from your library; Copy keeps both.';

  @override
  String browseMigrateSeries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Migrate $count series',
      one: 'Migrate 1 series',
    );
    return '$_temp0';
  }

  @override
  String get browseMigrateSeveral => 'Migrate several at once';

  @override
  String get browseMigrateSeveralFooter =>
      'Select series (or all of them) to find each one on your other sources and migrate them together.';

  @override
  String get browseMigrateThese => 'Migrate these';

  @override
  String browseMigrateTitleNamed(String title) {
    return 'Migrate $title';
  }

  @override
  String get browseMigrateTitles => 'Migrate titles';

  @override
  String get browseMigrateTitlesDetail => 'Move titles to another source';

  @override
  String get browseMigrateTo => 'To';

  @override
  String get browseMigrated => 'Migrated';

  @override
  String browseMigratedCount(int count) {
    return 'Migrated $count';
  }

  @override
  String get browseMigrating => 'Migrating…';

  @override
  String get browseMigrationAscending => 'Ascending';

  @override
  String get browseMigrationDeepSearch => 'Advanced search mode';

  @override
  String get browseMigrationDeepSearchFooter =>
      'Breaks down the title into keywords for a wider search';

  @override
  String get browseMigrationDescending => 'Descending';

  @override
  String get browseMigrationEnhancedWarning =>
      'These options are slow and dangerous and may lead to restrictions from sources';

  @override
  String get browseMigrationExtraKeywords => 'Additional keywords (optional)';

  @override
  String get browseMigrationExtraKeywordsFooter =>
      'Helps narrow down search results by adding additional keywords';

  @override
  String get browseMigrationHideUnmatched => 'Hide entries without a match';

  @override
  String get browseMigrationHideWithoutUpdates =>
      'Hide entries without newer chapters';

  @override
  String get browseMigrationHideWithoutUpdatesFooter =>
      'Only show entry if the match has additional chapters';

  @override
  String get browseMigrationPrioritizeByChapters =>
      'Match based on chapter number';

  @override
  String get browseMigrationPrioritizeByChaptersFooter =>
      'If enabled, chooses the match furthest ahead. Otherwise, picks the first match by source priority.';

  @override
  String get browseMigrationSortAlpha => 'Alphabetically';

  @override
  String get browseMigrationSortCount => 'Total entries';

  @override
  String get browseMigrationSortMenu => 'Sort';

  @override
  String get browseMihonExtensions => 'Mihon extensions';

  @override
  String browseMinutesLeft(int minutes) {
    return 'about $minutes min left';
  }

  @override
  String get browseModeChipHint =>
      'Switches between the sections that are turned on';

  @override
  String browseModeChipLabel(String mode) {
    return 'Mode, $mode';
  }

  @override
  String get browseMore => 'More';

  @override
  String browseMoreInLanguages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more in these languages',
    );
    return '$_temp0';
  }

  @override
  String browseMoreInOtherLanguages(int count) {
    return '$count more in other languages';
  }

  @override
  String browseMoreInYourLanguages(int count) {
    return '$count more in your languages';
  }

  @override
  String browseMoreLanguages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '+ $count languages',
      one: '+ 1 language',
    );
    return '$_temp0';
  }

  @override
  String browseMoreSourceLanguages(int count) {
    return '$count more · Source languages…';
  }

  @override
  String get browseMoreTile => 'More';

  @override
  String get browseMovies => 'Movies';

  @override
  String get browseMultiLanguageSources => 'Multi-language sources';

  @override
  String get browseNeedsCheck => 'Needs a quick check';

  @override
  String get browseNeedsCheckMessage =>
      'The site wants to confirm you are using a browser.';

  @override
  String browseNeedsDeviceExtensions(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'other': 'device',
    });
    String _temp1 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'other': 'device',
    });
    return 'This is a Mihon or Aniyomi repository. Its extensions run on this $_temp0, which needs extensions on this $_temp1 turned on.';
  }

  @override
  String get browseNeedsSetupAgain => 'Needs setting up again';

  @override
  String get browseNewerThanCurrent => 'Newer than current';

  @override
  String get browseNoAddonGivesInfo =>
      'No add-on gives show info. Add Cinemeta back in Sources.';

  @override
  String get browseNoAddonHasTitle => 'None of your add-ons has this title.';

  @override
  String get browseNoLanguages => 'None';

  @override
  String get browseNoLocalManga => 'No local manga';

  @override
  String get browseNoLocalMangaMessage =>
      'Import CBZ or ZIP files, or folders of images, from the Files app.';

  @override
  String get browseNoOtherSources => 'No other sources';

  @override
  String get browseNoOtherSourcesMessage =>
      'Install another source to move this title to it.';

  @override
  String get browseNoResults => 'No results found';

  @override
  String browseNoResultsFor(String query) {
    return 'No Results for “$query”';
  }

  @override
  String browseNoResultsIn(String sources) {
    return 'No results: $sources';
  }

  @override
  String get browseNoResultsShort => 'No results';

  @override
  String get browseNoRuntimeInBuild =>
      'This build doesn\'t include the extension runtime yet. It comes in a later beta.';

  @override
  String get browseNoSeriesLeft => 'No series left here';

  @override
  String get browseNoSettings => 'No settings';

  @override
  String get browseNoSourceSelected => 'Pick a source';

  @override
  String get browseNoSourcesInUse => 'No sources in use';

  @override
  String get browseNoSourcesInUseMessage =>
      'Sources your library series come from show here.';

  @override
  String browseNoSourcesMatch(String query) {
    return 'No installed sources match “$query”.';
  }

  @override
  String get browseNoSourcesYet => 'No sources yet';

  @override
  String get browseNoSourcesYetMessage =>
      'Install extensions from Browse to search across them.';

  @override
  String get browseNoSuccess => 'No successful request recorded';

  @override
  String get browseNoTitlesReturned => 'The source returned no titles';

  @override
  String get browseNoTitlesUseIt => 'No titles in your library use it';

  @override
  String get browseNotAStremioAddon =>
      'That link doesn\'t lead to a Stremio add-on.';

  @override
  String get browseNotAidokuList => 'This is not an Aidoku source list.';

  @override
  String get browseNotChanged => 'Not changed';

  @override
  String get browseNotFound => 'Not found on your sources';

  @override
  String browseNotInstalledCount(int count) {
    return '$count not installed';
  }

  @override
  String browseNotInstalledCountLanguages(int count, String languages) {
    return '$count not installed · $languages';
  }

  @override
  String browseNotInstalledHeader(int count) {
    return 'NOT INSTALLED · $count';
  }

  @override
  String get browseNotNow => 'Not now';

  @override
  String get browseNotResponding => 'Not responding';

  @override
  String get browseNotSelected => 'Not selected';

  @override
  String get browseNotSet => 'Not set';

  @override
  String get browseNotStremioAddonShort => 'Not a Stremio add-on';

  @override
  String get browseNotUsedYet => 'Not used yet';

  @override
  String get browseNotWebAddress => 'That doesn\'t look like a web address.';

  @override
  String browseNotesInLibrary(int count) {
    return '$count in library';
  }

  @override
  String browseNotesInstalled(int count) {
    return '$count installed';
  }

  @override
  String get browseNothingAddedMessage =>
      'Repositories, sources and servers you add show up here.';

  @override
  String get browseNothingAddedYet => 'Nothing added yet';

  @override
  String get browseNothingHereYet => 'Nothing here yet.';

  @override
  String get browseNothingInLanguages =>
      'Nothing in your languages. Open the list to see the others.';

  @override
  String get browseNothingInstalledYet => 'Nothing installed yet';

  @override
  String browseNothingMatches(String query) {
    return 'Nothing matches “$query”.';
  }

  @override
  String get browseNothingRemoved =>
      'Nothing in your library is removed or marked unwatched.';

  @override
  String get browseNothingToMigrate => 'Nothing to migrate';

  @override
  String get browseNothingToMigrateMessage =>
      'Titles in your library show here, grouped by their source.';

  @override
  String get browseNothingToShow => 'Nothing to show.';

  @override
  String get browseNothingYet => 'Nothing yet';

  @override
  String get browseNuvioMovies => 'Movies';

  @override
  String get browseNuvioTV => 'TV';

  @override
  String get browseOffline =>
      'You\'re offline. Check your connection and try again.';

  @override
  String get browseOldAidokuList =>
      'This is a source list for old versions of Aidoku, which this app cannot run.';

  @override
  String browseOnSource(String source) {
    return 'on $source';
  }

  @override
  String browseOnThisDevice(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'other': 'device',
    });
    return 'on this $_temp0';
  }

  @override
  String browseOnThisDeviceCapitalized(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'other': 'device',
    });
    return 'On this $_temp0';
  }

  @override
  String browseOnThisDeviceHeader(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'IPHONE',
      'other': 'DEVICE',
    });
    return 'ON THIS $_temp0';
  }

  @override
  String get browseOneList => 'One list';

  @override
  String browseOneListSection(String section) {
    return 'One list $section';
  }

  @override
  String get browseOneRowFooter =>
      'One row per source. It opens in the first of your languages; the language button switches. Other languages stay hidden: Settings › Source languages.';

  @override
  String get browseOnlyAddRepo => 'Only add the repo';

  @override
  String get browseOnlyYourLanguages =>
      'Only your languages are shown. Change them in Settings › Sources › Languages.';

  @override
  String get browseOpBrowsing => 'Browsing';

  @override
  String get browseOpDetails => 'Details';

  @override
  String get browseOpHealthCheck => 'Health check';

  @override
  String get browseOpLibraryUpdate => 'Library update';

  @override
  String get browseOpPages => 'Pages';

  @override
  String get browseOpStreams => 'Streams';

  @override
  String get browseOpen => 'Open';

  @override
  String get browseOpenIn => 'Open in';

  @override
  String get browseOpenInWebView => 'Open in WebView';

  @override
  String browseOpenNamed(String name) {
    return 'Open $name';
  }

  @override
  String get browseOpenStremio => 'Open stremio.com';

  @override
  String get browseOpensFirst => 'Opens first';

  @override
  String browseOpensIn(String name) {
    return '$name opens in';
  }

  @override
  String get browseOpensLanguage => 'Opens this language';

  @override
  String get browseOptionGetMore => 'Get more';

  @override
  String get browseOptionGetMoreDetail =>
      'Sources you can install, per repository';

  @override
  String get browseOptionGroupByLanguage => 'Group by language';

  @override
  String get browseOptionGroupByLanguageDetail => 'Off: one list, A to Z';

  @override
  String get browseOptionLastUsed => 'Last used';

  @override
  String get browseOptionLastUsedDetail => 'Your most recent source on top';

  @override
  String get browseOptionPinned => 'Pinned';

  @override
  String get browseOptionPinnedDetail => 'Sources you pinned';

  @override
  String get browseOptionsFooter =>
      'All on by default. Each section header also has a Hide button.';

  @override
  String get browseOptionsLabel => 'Browse options';

  @override
  String get browseOptionsTitle => 'Show in Sources';

  @override
  String get browseOrderAZ => 'A–Z';

  @override
  String get browseOrderNewest => 'Newest';

  @override
  String get browseOrderNotInstalled => 'Not installed';

  @override
  String get browseOrderPopular => 'Popular';

  @override
  String browseOtherLanguages(int count) {
    return 'Other languages · $count';
  }

  @override
  String get browsePassword => 'Password';

  @override
  String get browsePasswordStays =>
      'Your password stays on stremio.com. Not affiliated with Stremio.';

  @override
  String get browsePaste => 'Paste';

  @override
  String get browsePasteAddonLink =>
      'Paste an add-on\'s link. It usually ends in manifest.json; stremio:// links work too.';

  @override
  String get browsePasteLinkFirst => 'Paste a link first.';

  @override
  String get browsePasteNewLink => 'Paste a new link';

  @override
  String get browsePaused => 'Paused';

  @override
  String browsePausedNotAnswering(String server) {
    return 'Paused: $server isn\'t answering';
  }

  @override
  String browsePercentRead(int percent) {
    return '$percent percent read';
  }

  @override
  String get browsePickListFooter =>
      'Your languages open first; the rest stay folded. Each list loads as you scroll, so a repo of any size opens at once.';

  @override
  String get browsePickWhatToInstall => 'PICK WHAT TO INSTALL';

  @override
  String browsePickedCount(int count) {
    return '$count picked';
  }

  @override
  String get browsePin => 'Pin';

  @override
  String get browsePinned => 'Pinned';

  @override
  String get browsePinnedSources => 'Pinned sources';

  @override
  String get browsePopularAnime => 'Popular anime';

  @override
  String get browsePopularMovies => 'Popular movies';

  @override
  String browsePopularOn(String source) {
    return 'Popular on $source';
  }

  @override
  String get browsePopularTVShows => 'Popular TV shows';

  @override
  String get browsePrefNone => 'None';

  @override
  String get browsePreview => 'Preview';

  @override
  String get browseProvides => 'Provides';

  @override
  String browseProvidesCatalogs(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count catalogs',
      one: '1 catalog',
    );
    return '$_temp0';
  }

  @override
  String get browseProvidesStreams => 'Streams';

  @override
  String get browseProvidesSubtitles => 'Subtitles';

  @override
  String get browseQueueWaiting => 'Waiting';

  @override
  String get browseRead => 'Read';

  @override
  String get browseReadingRepo => 'Reading the repo…';

  @override
  String get browseReadingStremioLibrary => 'Reading your Stremio library…';

  @override
  String get browseRecentSearches => 'Recent searches';

  @override
  String browseRedownloadNote(String size) {
    return 'Use this if trying again doesn\'t help: it replaces the $size runtime.';
  }

  @override
  String get browseRemoveAddAgainLater => 'You can add it again later.';

  @override
  String get browseRemoveAddon => 'Remove add-on';

  @override
  String browseRemoveCount(int count) {
    return 'Remove $count';
  }

  @override
  String browseRemoveFailed(String name) {
    return 'Couldn’t remove $name';
  }

  @override
  String get browseRemoveFromContinue => 'Remove from Continue watching';

  @override
  String get browseRemoveFromHistory => 'Remove from history';

  @override
  String get browseRemoveFromLibrary => 'Remove from library';

  @override
  String browseRemoveItems(int count) {
    return 'Remove $count items?';
  }

  @override
  String get browseRemoveKeepSources => 'Remove, keep the sources';

  @override
  String browseRemoveLanguage(String name) {
    return 'Remove $name';
  }

  @override
  String browseRemoveNItems(int count) {
    return 'Remove $count items';
  }

  @override
  String browseRemoveNameQuestion(String name) {
    return 'Remove $name?';
  }

  @override
  String browseRemoveNamed(String name) {
    return 'Remove “$name”?';
  }

  @override
  String get browseRemoveOldEntries => 'Remove the old entries';

  @override
  String browseRemoveRecent(String query) {
    return 'Remove $query from recent searches';
  }

  @override
  String get browseRemoveRepository => 'Remove repository';

  @override
  String get browseRemoveShelf => 'Remove shelf';

  @override
  String get browseRemoveSource => 'Remove source';

  @override
  String browseRemoveWithSources(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Remove and its $count installed sources',
      one: 'Remove and its 1 installed source',
    );
    return '$_temp0';
  }

  @override
  String get browseReorder => 'Reorder';

  @override
  String get browseRepoAdultHidden => '18+ hidden';

  @override
  String get browseRepoAdultShown => '18+ shown';

  @override
  String get browseRepoAllLanguagesChip => 'All languages';

  @override
  String browseRepoAllLanguagesCount(int count) {
    return 'All languages ($count)';
  }

  @override
  String get browseRepoAniyomiUnusable =>
      'This is an Aniyomi anime extension repository. Yorin can\'t run Aniyomi extensions. For anime, add Stremio add-ons or plugins in Sources.';

  @override
  String get browseRepoChooseYourLanguages => 'Choose your languages…';

  @override
  String get browseRepoClearFilters => 'Clear filters';

  @override
  String browseRepoFormatLine(String format, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources',
      one: '$count source',
    );
    return '$format · $_temp0';
  }

  @override
  String browseRepoLanguageCount(String language, int count) {
    return '$language ($count)';
  }

  @override
  String browseRepoLanguageLabel(String value) {
    return 'Language: $value';
  }

  @override
  String get browseRepoMihonUnusable =>
      'This is a Mihon manga extension repository. Mihon extensions are Android apps: on iOS they run through a Suwayomi server. Connect one under Browse › Sources (guide: yorin.app/guides/suwayomi).';

  @override
  String get browseRepoNoMatch => 'No extensions match';

  @override
  String get browseRepoNoSources => 'This repo lists no sources.';

  @override
  String get browseRepoNoSourcesYet => 'This repository lists no sources yet.';

  @override
  String get browseRepoNotRecognised =>
      'Yorin doesn\'t recognise that link. Use a repository address (index.json, index.min.json, repo.json) or a server address.';

  @override
  String get browseRepoNothingInLanguages => 'Nothing in your languages here.';

  @override
  String get browseRepoSearchPrompt => 'Search extensions';

  @override
  String get browseRepoShowAllLanguages => 'Show all languages';

  @override
  String browseRepoSourcesLower(int count) {
    return '$count sources';
  }

  @override
  String get browseRepoStatusAll => 'All';

  @override
  String browseRepoStatusLabel(String value) {
    return 'Status: $value';
  }

  @override
  String get browseRepoStatusNotInstalled => 'Not installed';

  @override
  String get browseRepoStatusUpdates => 'Updates';

  @override
  String browseRepoSummary(String kind, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources',
    );
    return '$kind · $_temp0';
  }

  @override
  String get browseRepoUnusable =>
      'This link isn\'t a repository Yorin can use.';

  @override
  String get browseRepoYourLanguages => 'Your languages';

  @override
  String get browseRepository => 'Repository';

  @override
  String browseRepositoryWithCount(String count) {
    return 'Repository · $count';
  }

  @override
  String get browseReset => 'Reset';

  @override
  String get browseResumePoints => 'Resume points';

  @override
  String browseRetryFailed(int count) {
    return 'Retry $count failed';
  }

  @override
  String get browseRetryInstall => 'Retry install';

  @override
  String get browseRowContinueWatching => 'Continue watching';

  @override
  String get browseRowFeatured => 'Featured';

  @override
  String get browseRowGenres => 'Genres';

  @override
  String get browseRowNewMovies => 'New movies';

  @override
  String get browseRowNewShows => 'New shows';

  @override
  String get browseRowPopularMovies => 'Popular movies';

  @override
  String get browseRowPopularShows => 'Popular shows';

  @override
  String get browseRowRecommended => 'Recommended for you';

  @override
  String get browseRowTopMovies => 'Top rated movies';

  @override
  String get browseRowTopShows => 'Top rated shows';

  @override
  String browseRunExtensions(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'other': 'device',
    });
    return 'Run extensions on this $_temp0';
  }

  @override
  String browseRunExtensionsBeta(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'other': 'device',
    });
    return 'Run extensions on this $_temp0 (beta)';
  }

  @override
  String get browseRunsHere =>
      'Mihon and Aniyomi extensions run here, with no computer or server.';

  @override
  String get browseRunsHereOff =>
      'Runs Mihon and Aniyomi extensions here, with no computer or server.';

  @override
  String browseRunsOn(String server) {
    return 'Runs on $server';
  }

  @override
  String browseRunsOnServer(String server) {
    return 'Its extensions run on $server.';
  }

  @override
  String get browseRunsOnThisIPhone =>
      'Its extensions run on this iPhone (beta).';

  @override
  String browseRuntimeAniyomiOnDevice(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'other': 'device',
    });
    return 'Aniyomi on this $_temp0';
  }

  @override
  String get browseRuntimeCouldNotStart =>
      'The extension runtime couldn\'t start. Your library and progress are safe.';

  @override
  String get browseRuntimeDemo => 'Demo';

  @override
  String browseRuntimeMihonOnDevice(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'other': 'device',
    });
    return 'Mihon on this $_temp0';
  }

  @override
  String get browseRuntimeNotDownloaded =>
      'The extension runtime isn\'t downloaded yet. Your library and progress are safe.';

  @override
  String get browseRuntimeReady => 'Ready · starts when you open a source';

  @override
  String get browseRuntimeRunning => 'Running';

  @override
  String browseRuntimeRunningIn(String time) {
    return 'Running · started in $time';
  }

  @override
  String get browseRuntimeStarting => 'Starting…';

  @override
  String browseRuntimeTakes(String size) {
    return 'The runtime takes $size.';
  }

  @override
  String browseRuntimeUpdatedMessage(int version) {
    return 'Version $version is installed. Your extensions and CloudStream repositories are kept.';
  }

  @override
  String get browseRuntimeUpdatedTitle => 'Extensions on this iPhone updated';

  @override
  String get browseRuntimeYorinServer => 'Yorin server';

  @override
  String get browseScanWithAnother => 'Or scan it with another device';

  @override
  String get browseScopeAll => 'All';

  @override
  String get browseScopeAnime => 'Anime';

  @override
  String get browseScopeBooks => 'Books';

  @override
  String get browseScopeManga => 'Manga';

  @override
  String get browseScopeMoviesTV => 'Movies & TV';

  @override
  String get browseSearch => 'Search';

  @override
  String browseSearchAgainFor(String query) {
    return 'Search again for $query';
  }

  @override
  String get browseSearchAllSources => 'Search all sources';

  @override
  String get browseSearchAnime => 'Search anime';

  @override
  String get browseSearchEverything => 'Movies, shows, anime and manga';

  @override
  String get browseSearchLanguages => 'Search languages';

  @override
  String get browseSearchManga => 'Search manga';

  @override
  String browseSearchMode(String mode) {
    return 'Search $mode';
  }

  @override
  String browseSearchModeSources(String mode) {
    return 'Search $mode sources';
  }

  @override
  String get browseSearchMoviesAndShows => 'Search movies and shows';

  @override
  String get browseSearchMoviesShows => 'Search movies & shows';

  @override
  String get browseSearchNovels => 'Search novels';

  @override
  String get browseSearchNovelsMessage =>
      'Your library and every installed source.';

  @override
  String get browseSearchOtherSources => 'Search other sources';

  @override
  String browseSearchSource(String name) {
    return 'Search $name';
  }

  @override
  String browseSearchSourcesButton(String sources) {
    return 'Search $sources';
  }

  @override
  String browseSearchSourcesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Search $count sources',
    );
    return '$_temp0';
  }

  @override
  String get browseSearchTitle => 'Search';

  @override
  String browseSearchedProgress(int finished, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Searched $finished of $count sources',
    );
    return '$_temp0';
  }

  @override
  String browseSearchesSource(String source) {
    return 'Searches $source';
  }

  @override
  String get browseSearching => 'Searching…';

  @override
  String browseSecondsLeft(int seconds) {
    return 'about $seconds s left';
  }

  @override
  String get browseSecretsFooter =>
      'Keys and passwords are kept in the Keychain, never in backups.';

  @override
  String get browseSectionLastUsed => 'Last used';

  @override
  String get browseSectionMovies => 'Movies';

  @override
  String get browseSectionPinned => 'Pinned';

  @override
  String browseSectionSourcesCount(int count) {
    return 'Sources · $count';
  }

  @override
  String get browseSectionTVShows => 'TV shows';

  @override
  String get browseSeeAll => 'See all';

  @override
  String browseSeeAllNamed(String title) {
    return 'See all $title';
  }

  @override
  String get browseSeeOtherLanguages => 'See the other languages';

  @override
  String get browseSegmentDiscover => 'Discover';

  @override
  String get browseSegmentSources => 'Sources';

  @override
  String get browseSelect => 'Select';

  @override
  String browseSelectAll(int count) {
    return 'Select all $count';
  }

  @override
  String get browseSelectAllShort => 'Select all';

  @override
  String get browseSelectNone => 'Select none';

  @override
  String get browseSelectSources => 'Select sources';

  @override
  String get browseSelectToRemove => 'Select items to remove';

  @override
  String get browseSelected => 'Selected';

  @override
  String browseSelectedOf(int selected, int total) {
    return '$selected of $total selected';
  }

  @override
  String get browseSelectionMenu => 'Selection';

  @override
  String get browseSeriesNotInLibrary => 'The series is not in the library.';

  @override
  String get browseServer => 'Server';

  @override
  String get browseServerJellyfin => 'A Jellyfin or Emby server';

  @override
  String get browseServerOpds => 'An OPDS book server';

  @override
  String get browseServerPasswordForgotten =>
      'The server\'s sources leave your lists; its password is forgotten.';

  @override
  String get browseServerSuwayomi => 'A Suwayomi server';

  @override
  String get browseServesCatalogs => 'Catalogs';

  @override
  String get browseServesShowInfo => 'Show info';

  @override
  String get browseServesStreams => 'Streams';

  @override
  String get browseServesSubtitles => 'Subtitles';

  @override
  String get browseSettingNotSupported => 'Not supported in Yorin yet';

  @override
  String get browseSettings => 'Settings';

  @override
  String get browseSettingsBack => 'Settings';

  @override
  String get browseShareLink => 'Share link';

  @override
  String get browseSharedExtension => 'Installed as its own app';

  @override
  String get browseSharedFolders => 'Shared folders';

  @override
  String get browseSheetAbout => 'ABOUT';

  @override
  String get browseSheetInBrowse => 'IN BROWSE';

  @override
  String get browseSheetSourceSettings => 'SOURCE SETTINGS';

  @override
  String browseShelfOptions(String title) {
    return '$title options';
  }

  @override
  String get browseShow => 'Show';

  @override
  String browseShowAll(int count) {
    return 'Show all $count';
  }

  @override
  String browseShowAllNamed(String title) {
    return 'Show all $title';
  }

  @override
  String get browseShowAllShort => 'Show all';

  @override
  String get browseShowCatalogsInDiscover => 'Show its catalogs in Discover';

  @override
  String get browseShowEntry => 'Show entry';

  @override
  String get browseShowEveryLanguage => 'Show every language';

  @override
  String get browseShowEveryLanguageDetail => 'Off: one row per source';

  @override
  String get browseShowInBrowse => 'Show in Browse';

  @override
  String get browseShowInBrowseAndSearch => 'Show in Browse and search';

  @override
  String get browseShowLatest => 'Show latest';

  @override
  String browseShowMore(int count) {
    return 'Show $count more';
  }

  @override
  String get browseShowOnDiscover => 'Show on Discover';

  @override
  String get browseShowPopular => 'Show popular';

  @override
  String get browseShowSkipped => 'Show skipped';

  @override
  String get browseShowSources => 'Show sources';

  @override
  String get browseShows => 'Shows';

  @override
  String browseSiblingBook(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'This repository also has $count book sources',
      one: 'This repository also has 1 book source',
    );
    return '$_temp0';
  }

  @override
  String browseSiblingManga(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'This repository also has $count manga sources',
      one: 'This repository also has 1 manga source',
    );
    return '$_temp0';
  }

  @override
  String browseSiblingMedia(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'This repository also has $count anime and movie sources',
      one: 'This repository also has 1 anime and movie source',
    );
    return '$_temp0';
  }

  @override
  String get browseSignInAgain => 'Sign in again';

  @override
  String get browseSignInAndAdd => 'Sign in and add';

  @override
  String get browseSignInOnStremio => 'Sign in on stremio.com';

  @override
  String get browseSigned => 'Signed';

  @override
  String get browseSignedIn => 'Signed in';

  @override
  String browseSignedInAs(String email) {
    return 'Signed in as $email';
  }

  @override
  String get browseSignedLower => 'signed';

  @override
  String get browseSigningKeyNote =>
      'Checked against Yorin\'s signing key before it runs';

  @override
  String browseSiteAnswered(int code) {
    return 'The site answered with an error ($code). Check the link, or try again in a minute.';
  }

  @override
  String get browseSkip => 'Skip';

  @override
  String get browseSkipped => 'Skipped';

  @override
  String browseSkippedHeader(int count) {
    return 'Skipped · $count';
  }

  @override
  String get browseSomeRequestsFailed => 'Some requests failed';

  @override
  String get browseSourceFallbackTitle => 'Source';

  @override
  String get browseSourceLanguagesIntro =>
      'Browse, search and every Add repo screen show only these languages, for all kinds of sources and repos, on this device and your others.';

  @override
  String get browseSourceLanguagesTitle => 'Source languages';

  @override
  String get browseSourceList => 'Source list';

  @override
  String get browseSourceNoSettings => 'This source has no settings.';

  @override
  String browseSourceNumber(String id) {
    return 'Source $id';
  }

  @override
  String browseSourcesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources',
      one: '1 source',
    );
    return '$_temp0';
  }

  @override
  String browseSourcesInstalled(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources installed',
      one: '1 source installed',
    );
    return '$_temp0';
  }

  @override
  String browseSourcesNotAnswering(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources not answering',
      one: '1 source not answering',
    );
    return '$_temp0';
  }

  @override
  String browseSourcesSearched(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources searched',
      one: '1 source searched',
    );
    return '$_temp0';
  }

  @override
  String get browseSourcesSubtitle => 'Where each type of title comes from';

  @override
  String get browseSourcesTitle => 'Sources';

  @override
  String get browseSourcesToSearch => 'Sources to search';

  @override
  String get browseSourcesToSearchBatchFooter =>
      'Drag to change the order. Each series takes the first good title match, from the top down.';

  @override
  String get browseSourcesToSearchFooter =>
      'Drag to change the order sources are searched in. Your choice is remembered.';

  @override
  String get browseStatusDead => 'Dead';

  @override
  String get browseStatusDegraded => 'Degraded';

  @override
  String get browseStatusFailing => 'Failing';

  @override
  String get browseStatusHealthy => 'Healthy';

  @override
  String get browseStatusNeedsCloudflare => 'Needs Cloudflare check';

  @override
  String get browseStatusUnknown => 'Not checked yet';

  @override
  String get browseStop => 'Stop';

  @override
  String get browseStopMigrating => 'Stop migrating?';

  @override
  String get browseStopMigratingMessage =>
      'Series already migrated stay migrated. The ones running now finish first.';

  @override
  String get browseStopSearching => 'Stop searching';

  @override
  String get browseStreamsOrder =>
      'Streams are listed in this order. Drag to change it.';

  @override
  String get browseStremioConnectedFooter =>
      'Disconnect ends the session on Stremio and deletes its key from this iPhone. What you imported stays.';

  @override
  String get browseStremioDisconnectMessage =>
      'This ends the session on Stremio and deletes its key from this iPhone. What you imported stays.';

  @override
  String get browseStremioLinkInstructions =>
      'Go to link.stremio.com, sign in and enter this code. Yorin carries on by itself.';

  @override
  String get browseStremioNoCode => 'Stremio didn\'t give a code.';

  @override
  String get browseStremioRefused => 'Stremio refused the request.';

  @override
  String get browseStremioSessionEnded =>
      'Your Stremio session ended. Sign in again.';

  @override
  String get browseStremioSignedOutFooter =>
      'Add your AniList, MyAnimeList, Trakt and Simkl lists, or your Stremio library and progress. Yorin only reads; nothing changes on Stremio.';

  @override
  String get browseStremioUnreachable =>
      'Stremio couldn\'t be reached. Try again in a moment.';

  @override
  String get browseTabAnime => 'Anime';

  @override
  String get browseTabBooks => 'Books';

  @override
  String get browseTabManga => 'Manga';

  @override
  String get browseTabMoviesTV => 'Movies & TV';

  @override
  String browseTabletSubtitle(String mode) {
    return '$mode sources';
  }

  @override
  String get browseTakesAidoku => 'Aidoku lists';

  @override
  String get browseTakesBookPlugins => 'Book plugin lists';

  @override
  String get browseTakesHeader => 'THE SAME BOX ALSO TAKES';

  @override
  String get browseTakesJellyfin => 'Jellyfin and Emby';

  @override
  String get browseTakesMangaRepos => 'Manga repos';

  @override
  String get browseTakesMediaRepos => 'Anime and movie repos';

  @override
  String get browseTakesNuvio => 'Nuvio and SkyStream';

  @override
  String get browseTakesOpds => 'OPDS book servers';

  @override
  String get browseTakesStremio => 'Stremio add-ons';

  @override
  String get browseTapToSearchManually => 'Tap to search manually';

  @override
  String get browseTheyStay => 'They stay in your library.';

  @override
  String get browseTheyStayMigrate =>
      'They stay in your library and can be migrated to another source.';

  @override
  String get browseTimedOut => 'Timed out';

  @override
  String get browseTitle => 'Browse';

  @override
  String browseTitleInLibrary(String title) {
    return '$title, In library';
  }

  @override
  String get browseTitleLinkBroken => 'This title\'s link is broken.';

  @override
  String browseTitlesCouldNotBePlaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count titles couldn’t be placed',
    );
    return '$_temp0';
  }

  @override
  String browseTitlesSavedInStremio(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count titles saved in Stremio',
    );
    return '$_temp0';
  }

  @override
  String get browseTitlesStay => 'Titles in your library stay.';

  @override
  String browseTitlesUseIt(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count titles in your library use it. They stay in your library.',
      one: '1 title in your library use it. They stay in your library.',
    );
    return '$_temp0';
  }

  @override
  String browseTitlesUseThese(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count titles in your library use these.',
      one: '1 title in your library use these.',
    );
    return '$_temp0';
  }

  @override
  String browseTitlesUseThis(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count titles in your library use this.',
      one: '1 title in your library use this.',
    );
    return '$_temp0';
  }

  @override
  String get browseToday => 'today';

  @override
  String browseTopMatch(String summary) {
    return 'Top match: $summary';
  }

  @override
  String get browseTopMatchCounting => 'Top match: counting chapters…';

  @override
  String get browseTopMatchUnavailable => 'Top match: chapters unavailable';

  @override
  String get browseTry => 'Try';

  @override
  String get browseTryAgain => 'Try again';

  @override
  String get browseTryNewMessage =>
      'Shelves of covers, a featured carousel, and a layout you arrange.';

  @override
  String get browseTryNewTitle => 'Try the new Browse';

  @override
  String browseTurnOnDeviceExtensions(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'other': 'device',
    });
    return 'Turn on extensions on this $_temp0';
  }

  @override
  String get browseTypeOrPasteLink => 'Type or paste a link';

  @override
  String get browseTypeTV => 'TV';

  @override
  String get browseTypes => 'Types';

  @override
  String get browseUninstall => 'Uninstall';

  @override
  String get browseUninstallMessage =>
      'Titles in your library stay. You can install it again from its repository.';

  @override
  String browseUninstallTitle(String name) {
    return 'Uninstall $name?';
  }

  @override
  String get browseUnknownIdsSkipped =>
      'Titles with an id Yorin doesn’t know are counted and skipped.';

  @override
  String get browseUnknownLink => 'Yorin can\'t tell what this link is.';

  @override
  String get browseUnknownTitle => 'Unknown title';

  @override
  String get browseUnpacking => 'Checking and unpacking…';

  @override
  String get browseUnpin => 'Unpin';

  @override
  String get browseUntrustedExtensions => 'Untrusted';

  @override
  String get browseUntrustedMessage =>
      'Malicious extensions can read any stored login credentials or execute arbitrary code.\n\nBy trusting this extension, you accept these risks.';

  @override
  String get browseUntrustedTitle => 'Untrusted extension';

  @override
  String get browseUnverified => 'Unverified';

  @override
  String get browseUnverifiedHint =>
      'Unverified: Yorin can\'t check these sources\' scripts. They run in their own sandbox, but only install sources you trust.';

  @override
  String get browseUnverifiedLower => 'unverified';

  @override
  String get browseUnverifiedRepo => 'Unverified repo';

  @override
  String get browseUnverifiedRepository => 'Unverified repository';

  @override
  String get browseUpdateAddon => 'Update add-on';

  @override
  String get browseUpdateAll => 'Update all';

  @override
  String browseUpdateCount(int count) {
    return 'Update $count';
  }

  @override
  String get browseUpdated => 'Updated';

  @override
  String browseUpdatedChip(String when) {
    return 'Updated $when';
  }

  @override
  String browseUpdatesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count updates',
      one: '1 update',
    );
    return '$_temp0';
  }

  @override
  String get browseUpdating => 'Updating…';

  @override
  String get browseUpdatingRuntime => 'Updating extensions on this iPhone…';

  @override
  String browseUsedByTitles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Used by $count titles in your library',
      one: 'Used by 1 title in your library',
    );
    return '$_temp0';
  }

  @override
  String get browseUser => 'User';

  @override
  String get browseUserOptional => 'User (only if it has a password)';

  @override
  String browseValueRejected(String source) {
    return '$source didn\'t accept that value.';
  }

  @override
  String get browseVersion => 'Version';

  @override
  String get browseViewOptions => 'View options';

  @override
  String get browseWaiting => 'Waiting';

  @override
  String get browseWaitingForStremio => 'Waiting for Stremio…';

  @override
  String get browseWatch => 'Watch';

  @override
  String get browseWatchProgress => 'Watch progress';

  @override
  String get browseWatchProgressSubtitle =>
      'Watched episodes and resume points';

  @override
  String get browseWebView => 'WebView';

  @override
  String get browseWhatIsRepository => 'What is a repository?';

  @override
  String get browseWhatToAdd => 'What can I add here?';

  @override
  String get browseWhatToAddAddonsPlugins =>
      'Stremio add-ons and Nuvio or SkyStream plugins go under Add-ons and Plugins in the anime and TV sources.';

  @override
  String get browseWhatToAddAidoku => 'Aidoku source lists (index.min.json)';

  @override
  String get browseWhatToAddAidokuNotHere =>
      'Aidoku source lists: use Yorin on iPhone or the desktop app';

  @override
  String get browseWhatToAddAniyomiAndroidOnly =>
      'Aniyomi anime repositories work only in Yorin for Android.';

  @override
  String get browseWhatToAddAniyomiRepos =>
      'Aniyomi anime extension repositories';

  @override
  String get browseWhatToAddMihonRepos =>
      'Mihon and Tachiyomi extension repositories';

  @override
  String get browseWhatToAddMihonViaSuwayomi =>
      'Mihon and Tachiyomi repositories run through a Suwayomi server: connect one under Browse › Sources (guide: yorin.app/guides/suwayomi).';

  @override
  String get browseWhatToAddYorinRepos =>
      'Yorin extension repositories (index.json)';

  @override
  String get browseWhenMigrating => 'When migrating';

  @override
  String browseWorksOn(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'iPad': 'iPad',
      'tablet': 'this tablet',
      'other': 'this phone',
    });
    return 'Works on $_temp0';
  }

  @override
  String get browseYorinAccount => 'Yorin account';

  @override
  String get browseYorinAccountDetail => 'Your sources on every device';

  @override
  String get browseYorinAccountSignIn => 'Sign in to copy your sources';

  @override
  String get browseYourAddOns => 'Your add-ons';

  @override
  String get browseYourLanguages => 'Your languages';

  @override
  String get browseYourServers => 'Your servers';

  @override
  String get browseYourSources => 'Your sources';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonClose => 'Close';

  @override
  String get commonDelete => 'Delete';

  @override
  String get commonDone => 'Done';

  @override
  String get commonEdit => 'Edit';

  @override
  String get commonOff => 'Off';

  @override
  String get commonOk => 'OK';

  @override
  String get commonRemove => 'Remove';

  @override
  String get commonRetry => 'Retry';

  @override
  String get commonSave => 'Save';

  @override
  String get coreAccountCodeExpired =>
      'That code has expired. Show a new one on the other device.';

  @override
  String get coreAccountCodeUsed => 'That code was already used.';

  @override
  String get coreAccountInvalidResponse =>
      'Yorin\'s server sent something unexpected.';

  @override
  String get coreAccountPlatformDesktop => 'Desktop';

  @override
  String coreAccountServerSaid(int status) {
    return 'Yorin\'s server said $status.';
  }

  @override
  String get coreAccountSignedOut =>
      'You\'re signed out of your Yorin account.';

  @override
  String get coreAccountSyncUnavailable =>
      'Sync isn\'t available for this account.';

  @override
  String get coreAccountWaitlist =>
      'This account is on the Yorin beta waitlist.';

  @override
  String get coreAddonNeedsSetup => 'Needs setting up again';

  @override
  String get coreAidokuUnsupported =>
      'Aidoku sources are not supported in this version of the app yet.';

  @override
  String get coreAppIconFailed => 'The icon couldn\'t be changed.';

  @override
  String coreAutoScrollSpeed(int step, int wordsPerMinute) {
    return 'Speed $step · about $wordsPerMinute words a minute';
  }

  @override
  String get coreBack => 'Back';

  @override
  String coreBookFrom(String catalog) {
    return 'From $catalog';
  }

  @override
  String coreBookOfSeries(String position, String series) {
    return 'Book $position of $series';
  }

  @override
  String coreBookRatingCount(int count, String formatted) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$formatted ratings',
      one: '$formatted rating',
    );
    return '$_temp0';
  }

  @override
  String get coreBookRowFirstPublished => 'First published';

  @override
  String get coreBookRowPages => 'Pages';

  @override
  String get coreBookRowPublisher => 'Publisher';

  @override
  String get coreBookRowRating => 'Rating';

  @override
  String get coreBookRowSeries => 'Series';

  @override
  String coreBookSeries(String series) {
    return '$series series';
  }

  @override
  String coreBookServerDetail(String serverType) {
    return 'Books · OPDS · $serverType';
  }

  @override
  String get coreBrowserChallenge =>
      'The site is showing a Cloudflare check in the browser.';

  @override
  String coreBrowserFailed(String message) {
    return 'Browser request failed: $message';
  }

  @override
  String get coreBrowserTimedOut => 'Browser request timed out.';

  @override
  String get coreChangeMode => 'Change mode';

  @override
  String coreChapterCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
      one: '1 chapter',
    );
    return '$_temp0';
  }

  @override
  String coreChapterNumber(String number) {
    return 'Chapter $number';
  }

  @override
  String get coreChapters => 'Chapters';

  @override
  String get coreCloseMenu => 'Close menu';

  @override
  String coreCloudflareCheck(String site) {
    return '$site is showing a Cloudflare check. Open it in WebView to pass it.';
  }

  @override
  String get coreContinueReading => 'Continue reading';

  @override
  String coreDateAbbreviated(String month, int day, int year) {
    return '$month $day, $year';
  }

  @override
  String get coreDatePickerChoosesMonth => 'Chooses the month and year';

  @override
  String get coreDatePickerNextMonth => 'Next month';

  @override
  String get coreDatePickerPreviousMonth => 'Previous month';

  @override
  String get coreDatePickerShowsDays => 'Shows the days';

  @override
  String coreDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String get coreDismiss => 'Dismiss';

  @override
  String get coreDownloadBadAddress => 'Bad address';

  @override
  String coreDownloadDownloadedSize(String size) {
    return 'Downloaded · $size';
  }

  @override
  String coreDownloadDownloadingPercent(int percent) {
    return 'Downloading · $percent%';
  }

  @override
  String get coreDownloadExtensionMissing => 'Extension not installed';

  @override
  String get coreDownloadFailed => 'Download failed';

  @override
  String get coreDownloadFileGone => 'The file is gone';

  @override
  String get coreDownloadMediaNotReady => 'Media isn\'t ready yet';

  @override
  String get coreDownloadNoDownloadable => 'No stream that can be downloaded';

  @override
  String coreDownloadNoDownloadableReason(String reason) {
    return 'No stream that can be downloaded: $reason';
  }

  @override
  String get coreDownloadNoPages => 'The chapter has no pages';

  @override
  String get coreDownloadNoPlaylist =>
      'The server didn\'t answer with a playlist';

  @override
  String get coreDownloadNoStream => 'No stream was found for this episode';

  @override
  String get coreDownloadOnlyMkv =>
      'Only MKV streams were found, and they can\'t be downloaded';

  @override
  String get coreDownloadOnlyTorrents =>
      'Only torrents were found, and torrents can\'t be downloaded';

  @override
  String coreDownloadPageFailed(int page, String reason) {
    return 'Page $page: $reason';
  }

  @override
  String get coreDownloadPaused => 'Paused';

  @override
  String get coreDownloadPreparing => 'Preparing';

  @override
  String get coreDownloadQueued => 'Queued';

  @override
  String get coreDownloadStreamRefused => 'The server refused the stream';

  @override
  String get coreDownloadWaitingConnection => 'Waiting for a connection';

  @override
  String get coreDownloadWaitingWifi => 'Waiting for Wi-Fi';

  @override
  String coreEpubDamaged(String detail) {
    return 'The EPUB is damaged: $detail';
  }

  @override
  String coreEpubMissing(String part) {
    return 'The EPUB has no $part.';
  }

  @override
  String get coreEpubNotEpub => 'The file is not an EPUB.';

  @override
  String coreExtensionHostApi(int required, int available) {
    return 'The extension needs host API $required; this app provides $available. Update the app.';
  }

  @override
  String coreExtensionInstalledLine(String installed) {
    return 'Installed · v$installed';
  }

  @override
  String coreExtensionUpdateLine(String latest, String installed) {
    return 'Update to v$latest · installed v$installed';
  }

  @override
  String get coreExtensionsPausedOnIphone =>
      'Extensions on this iPhone are paused.';

  @override
  String get coreExtensionsStartingOnIphone =>
      'Starting extensions on this iPhone…';

  @override
  String get coreFailed => 'failed';

  @override
  String get coreFileEmpty => 'The file is empty.';

  @override
  String get coreFinishAccount => 'Open account';

  @override
  String get coreFinishAddServer => 'Add server';

  @override
  String get coreFinishAllDone => 'All done. Nothing is left from the update.';

  @override
  String get coreFinishDownloads => 'Open downloads';

  @override
  String get coreFinishFindTitles => 'Search for them';

  @override
  String get coreFinishFooter =>
      'A row goes away when it is fixed. Your old data stays on this device.';

  @override
  String get coreFinishIntro =>
      'Everything else came with you. These need a hand, whenever you have time.';

  @override
  String get coreFinishLogIn => 'Log in';

  @override
  String get coreFinishMarkDone => 'Mark as done';

  @override
  String get coreFinishNeedsYou => 'Needs you';

  @override
  String get coreFinishNow => 'Fix these now';

  @override
  String get coreFinishOpenSources => 'Open Sources';

  @override
  String coreFinishRow(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count things did not come over',
      one: '1 thing did not come over',
    );
    return '$_temp0';
  }

  @override
  String coreFinishStillMissing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count titles still could not be moved. Search for them and add them again.',
      one: '1 title still could not be moved. Search for it and add it again.',
    );
    return '$_temp0';
  }

  @override
  String get coreFinishTitle => 'Finish the update';

  @override
  String get coreFinishTranslation => 'Open Translation';

  @override
  String get coreFolderNotWritable =>
      'Yorin can\'t write to that folder. Pick a folder on this device\'s storage.';

  @override
  String get coreFontFileType => 'Pick a TTF, OTF, WOFF or WOFF2 font file.';

  @override
  String get coreGenres => 'Genres';

  @override
  String get coreHardcoverUnauthorized =>
      'Hardcover didn\'t accept that token. Make a new one in Settings, Tracking.';

  @override
  String get coreHlsEmpty => 'The stream has nothing to download.';

  @override
  String get coreHlsLive => 'Live streams can\'t be downloaded.';

  @override
  String get coreHlsProtected =>
      'This stream is protected and can\'t be downloaded.';

  @override
  String get coreHttpCancelled => 'Cancelled.';

  @override
  String coreHttpCertRefused(String step, String server) {
    return '$step failed: the secure connection to $server was refused.';
  }

  @override
  String coreHttpFailed(String step, String reason) {
    return '$step failed: $reason';
  }

  @override
  String coreHttpLookupFailed(String step, String server) {
    return '$step failed: couldn\'t look up $server. A DNS blocker may be filtering it.';
  }

  @override
  String coreHttpOffline(String step, String server) {
    return '$step failed: you are offline or $server is unreachable.';
  }

  @override
  String get coreHttpTheServer => 'The server';

  @override
  String coreHttpTimedOut(String step, String server, int seconds) {
    return '$step timed out: $server didn\'t answer within $seconds seconds. Check the connection (a VPN or a DNS blocker can stall it) and try again.';
  }

  @override
  String get coreImportAccountFailed =>
      'Your Yorin account could not be moved; sign in again in Settings.';

  @override
  String get coreImportAccountsName => 'Accounts and logins';

  @override
  String get coreImportAiKeysFailed =>
      'Some AI keys could not be moved; enter them again in Settings › Translation › My AI keys.';

  @override
  String get coreImportBackupFolderName => 'Automatic backup folder';

  @override
  String coreImportCouldNotRead(String error) {
    return 'Yorin could not read the old library: $error';
  }

  @override
  String coreImportCountCategories(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count categories',
    );
    return '$_temp0';
  }

  @override
  String coreImportCountManga(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count manga',
    );
    return '$_temp0';
  }

  @override
  String coreImportCountMedia(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count shows and movies',
    );
    return '$_temp0';
  }

  @override
  String coreImportCountNovels(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count novels',
    );
    return '$_temp0';
  }

  @override
  String coreImportCountOf(String name, int imported, int total) {
    return '$name: $imported of $total';
  }

  @override
  String coreImportCountTrackerLinks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tracker links',
    );
    return '$_temp0';
  }

  @override
  String get coreImportCountsLower =>
      'Some of your data did not come across. Your old data is still on this device.';

  @override
  String get coreImportCoversFailed =>
      'Some custom covers could not be moved; choose them again on each title\'s page.';

  @override
  String get coreImportCustomCoversName => 'Custom covers';

  @override
  String coreImportEntriesNotMoved(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count titles could not be moved. Search for them and add them again.',
      one: '1 title could not be moved. Search for it and add it again.',
    );
    return '$_temp0';
  }

  @override
  String get coreImportEpisodeDownloadsLost =>
      'These downloaded episodes could not be carried over from the old app; download them again from the title\'s page.';

  @override
  String get coreImportEpisodeDownloadsUnfinished =>
      'These episode downloads were not finished when you updated; download them again from the title\'s page.';

  @override
  String get coreImportEpisodeDownloadsWaiting =>
      'There was not enough free space to carry these downloaded episodes over. Free some space; they are tried again the next time the app starts.';

  @override
  String get coreImportFailedTitle => 'Your library didn\'t move over';

  @override
  String get coreImportFileStoresName =>
      'Custom covers, plugins and the reader font';

  @override
  String get coreImportFilesName => 'Extensions, saved chapters and covers';

  @override
  String get coreImportFolderFailed =>
      'A folder could not be opened; choose it again in Settings › Backup.';

  @override
  String get coreImportFriendsSessionName => 'The Friends League session';

  @override
  String coreImportKeysFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count saved keys (Stremio, TorBox, sources) could not be moved; enter them again.',
      one: '1 saved key (Stremio, TorBox, sources) could not be moved; enter it again.',
    );
    return '$_temp0';
  }

  @override
  String get coreImportLabelCategories => 'Categories';

  @override
  String coreImportLabelCategory(String category) {
    return 'Titles in $category';
  }

  @override
  String get coreImportLabelExtensions => 'Installed extensions';

  @override
  String get coreImportLabelFiles => 'Downloaded files';

  @override
  String get coreImportLabelHistory => 'History';

  @override
  String get coreImportLabelRead => 'Read chapters and watched episodes';

  @override
  String get coreImportLabelRepos => 'Extension repositories';

  @override
  String get coreImportLabelSavedChapters => 'Saved book chapters';

  @override
  String get coreImportLabelSettings => 'Settings';

  @override
  String get coreImportLabelTracking => 'Tracker links';

  @override
  String get coreImportLabelTrusted => 'Trusted extensions';

  @override
  String get coreImportLogInAgain => 'Log in again in Settings > Tracking.';

  @override
  String coreImportLoginNames(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count logins could not be moved; sign in again in Settings.',
      one: '1 login could not be moved; sign in again in Settings.',
    );
    return '$_temp0';
  }

  @override
  String get coreImportLoginsFailed =>
      'Your logins could not be moved; sign in again in Settings.';

  @override
  String get coreImportModelsFailed =>
      'Some AI models could not be moved; download them again in Settings › Translation › On device.';

  @override
  String coreImportMovedOver(String items) {
    return 'Moved over: $items.';
  }

  @override
  String get coreImportNoSpace =>
      'There is not enough free space to move your library. Free up some space, then try again. Your old data is untouched.';

  @override
  String coreImportNovelChaptersMissed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count downloaded novel chapters could not be moved; download them again.',
    );
    return '$_temp0';
  }

  @override
  String coreImportNovelPluginsBroken(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count installed book sources changed or are missing their files; reinstall them from their repository.',
      one: '1 installed book source changed or is missing its file; reinstall it from its repository.',
    );
    return '$_temp0';
  }

  @override
  String coreImportPartFailed(String part) {
    return '$part could not be moved; set it up again in Settings.';
  }

  @override
  String get coreImportPinFailed =>
      'Your reading lock PIN could not be moved; set a new one in Settings › Habits.';

  @override
  String get coreImportPinName => 'Reading lock PIN';

  @override
  String get coreImportPluginsFailed =>
      'Some plugin repositories could not be moved; add them again in Extensions › Plugins.';

  @override
  String get coreImportPluginsName => 'Plugin repositories';

  @override
  String coreImportQueuedChaptersLost(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count chapters were still waiting to download; download them again.',
      one: '$count chapter was still waiting to download; download it again.',
    );
    return '$_temp0';
  }

  @override
  String get coreImportQueuedChaptersName => 'The chapter download queue';

  @override
  String get coreImportReaderFontName => 'The book reader\'s font';

  @override
  String get coreImportRestoreFromBackup => 'Restore from backup';

  @override
  String get coreImportRestoreHowFolder =>
      'Open Settings › Backup › Restore and pick the newest file in the \"autobackup\" folder of the backup folder the old app used.';

  @override
  String get coreImportRestoreHowLast =>
      'Open Settings › Backup › Restore and pick the last backup the old app made.';

  @override
  String get coreImportRestoredFromAutoBackup =>
      'Restored from the old app\'s last automatic backup. Log in to your trackers again in Settings › Tracking.';

  @override
  String coreImportSchemaNewer(int version, int expected) {
    return 'tachiyomi.db is at schema $version, newer than this importer knows ($expected).';
  }

  @override
  String coreImportSchemaOlder(int version, int expected) {
    return 'tachiyomi.db is at schema $version, older than the last Yorin release ($expected). Open the last Android release once so it updates, or restore a backup.';
  }

  @override
  String get coreImportSeasonMapName => 'Remembered anime seasons';

  @override
  String coreImportServerListOf(String kind) {
    return 'All $kind servers';
  }

  @override
  String coreImportServerSecretsFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count server passwords or tokens could not be moved; sign in to those servers again.',
      one: '1 server password or token could not be moved; sign in to that server again.',
    );
    return '$_temp0';
  }

  @override
  String coreImportServersFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count servers could not be moved; add them again in Settings.',
      one: '1 server could not be moved; add it again in Settings.',
    );
    return '$_temp0';
  }

  @override
  String get coreImportServersName => 'Servers and their passwords';

  @override
  String get coreImportSettingsFailed =>
      'Some settings could not be moved; check them in Settings.';

  @override
  String get coreImportSettingsMoved => 'Your settings moved over.';

  @override
  String get coreImportSmallStoresName =>
      'Stremio account details and the download queue';

  @override
  String get coreImportSourceSettingsName => 'Source settings and saved keys';

  @override
  String get coreImportSourcesName => 'Book and manga sources';

  @override
  String get coreImportSubtitleTranslationsLost =>
      'Translated subtitles saved for these episodes could not be kept; translate them again in the player.';

  @override
  String get coreImportSyncFolderName => 'Sync folder';

  @override
  String get coreImportTrackerLoginsName => 'Tracker logins';

  @override
  String get coreImportTranslationName => 'Translation settings and AI keys';

  @override
  String coreImportVideoSourcesFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count installed video sources could not be moved.',
      one: '1 installed video source could not be moved.',
    );
    return '$_temp0';
  }

  @override
  String get coreImportWelcomeTitle => 'Welcome to the new Yorin';

  @override
  String get coreInLibrary => 'In library';

  @override
  String coreInLibraryLabel(String title) {
    return '$title, In library';
  }

  @override
  String get coreIntentAlreadyUpdating => 'Your library is already updating.';

  @override
  String get coreIntentCheckingLibrary =>
      'Checking your library for new chapters.';

  @override
  String get coreIntentNotReady => 'The library isn\'t ready yet.';

  @override
  String get coreIntentNothingToContinue =>
      'There\'s nothing to continue. Start a series first.';

  @override
  String coreIntentOpening(String title) {
    return 'Opening $title.';
  }

  @override
  String get coreInviteApproved =>
      'You\'re in. Your library starts syncing now.';

  @override
  String get coreInviteExpired => 'That code has expired.';

  @override
  String get coreInviteInvalid =>
      'That code doesn\'t exist. Check it and try again.';

  @override
  String get coreInviteUsedUp => 'That code has been used up.';

  @override
  String get coreJustStarted => 'Just started';

  @override
  String coreLibraryOpenFailed(String message) {
    return 'Your library could not be opened: $message';
  }

  @override
  String get coreLinkBookOpenFailed => 'Couldn\'t open the book';

  @override
  String get coreLinkContinueFailed => 'Couldn\'t continue';

  @override
  String coreLinkCountShows(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count shows',
    );
    return '$_temp0';
  }

  @override
  String get coreLinkNothingNew => 'Nothing new to add.';

  @override
  String get coreLinkPaperbackMessage =>
      'Restore Paperback backups from Settings › Backup.';

  @override
  String get coreLinkPaperbackTitle => 'Paperback backup';

  @override
  String get coreLinkRestoreFailed => 'Couldn\'t restore the backup';

  @override
  String coreLinkRestoreMessage(String fileName) {
    return '$fileName will be added to your library.';
  }

  @override
  String get coreLinkRestoreTitle => 'Restore this backup?';

  @override
  String coreLinkRestored(String items) {
    return 'Restored $items.';
  }

  @override
  String get coreLinkTraktLoginFailed => 'Couldn\'t log in to Trakt';

  @override
  String get coreListSeparator => ', ';

  @override
  String get coreLocalSource => 'Local source';

  @override
  String coreLockReason(String appName) {
    return 'Unlock $appName';
  }

  @override
  String coreLockTitle(String appName) {
    return '$appName is locked';
  }

  @override
  String get coreLockUnlock => 'Unlock';

  @override
  String get coreLoginApiAddress => 'API address';

  @override
  String get coreLoginApiKey => 'API key';

  @override
  String get coreLoginApiToken => 'API token';

  @override
  String get coreLoginEmail => 'Email';

  @override
  String get coreLoginPassword => 'Password';

  @override
  String get coreLoginServerAddress => 'Server address';

  @override
  String get coreLoginUsername => 'Username';

  @override
  String coreMalNoReturn(String url) {
    return 'MyAnimeList didn\'t return to the app. In your MAL API client settings, the App Redirect URL must be $url';
  }

  @override
  String coreMatchAniListUnavailable(String source) {
    return 'AniList unavailable — showing $source search';
  }

  @override
  String coreMatchAniListUnknown(String source) {
    return 'AniList doesn\'t know this title — showing $source search';
  }

  @override
  String coreMatchScore(int score) {
    return '$score% title match';
  }

  @override
  String get coreMatchVerified => 'Verified by MAL id';

  @override
  String coreMediaSourceApi(int required, int available) {
    return 'This source needs media API $required; the app supports $available. Update the app.';
  }

  @override
  String coreMediaSourceIntegrity(String expected, String actual) {
    return 'The source\'s file does not match its repository (expected $expected…, got $actual…).';
  }

  @override
  String coreMediaSourceLoadFailed(String reason) {
    return 'The media source could not be loaded: $reason';
  }

  @override
  String coreMediaSourceNotInstalled(int id) {
    return 'Media source $id is not installed.';
  }

  @override
  String get coreModeAnime => 'Anime';

  @override
  String get coreModeManga => 'Manga';

  @override
  String get coreModeMoviesTv => 'Movies & TV';

  @override
  String get coreMonthApril => 'April';

  @override
  String get coreMonthAugust => 'August';

  @override
  String get coreMonthDecember => 'December';

  @override
  String get coreMonthFebruary => 'February';

  @override
  String get coreMonthJanuary => 'January';

  @override
  String get coreMonthJuly => 'July';

  @override
  String get coreMonthJune => 'June';

  @override
  String get coreMonthMarch => 'March';

  @override
  String get coreMonthMay => 'May';

  @override
  String get coreMonthNovember => 'November';

  @override
  String get coreMonthOctober => 'October';

  @override
  String get coreMonthSeptember => 'September';

  @override
  String get coreMonthShortApr => 'Apr';

  @override
  String get coreMonthShortAug => 'Aug';

  @override
  String get coreMonthShortDec => 'Dec';

  @override
  String get coreMonthShortFeb => 'Feb';

  @override
  String get coreMonthShortJan => 'Jan';

  @override
  String get coreMonthShortJul => 'Jul';

  @override
  String get coreMonthShortJun => 'Jun';

  @override
  String get coreMonthShortMar => 'Mar';

  @override
  String get coreMonthShortMay => 'May';

  @override
  String get coreMonthShortNov => 'Nov';

  @override
  String get coreMonthShortOct => 'Oct';

  @override
  String get coreMonthShortSep => 'Sep';

  @override
  String coreMonthYear(String month, int year) {
    return '$month $year';
  }

  @override
  String get coreNetworkRequestFailed => 'The network request failed.';

  @override
  String coreNoAnswerFrom(String host) {
    return 'No answer from $host';
  }

  @override
  String get coreNoChaptersFound => 'No chapters found';

  @override
  String get coreNotNow => 'Not now';

  @override
  String get coreNovelPhaseChecking => 'Checking the source';

  @override
  String get coreNovelPhaseDownloading => 'Downloading';

  @override
  String get coreNovelPhasePreparing => 'Preparing the download';

  @override
  String get coreNovelPhaseResolving => 'Getting the download link';

  @override
  String coreNovelPhaseSecondsLeft(String status, int seconds) {
    return '$status — ${seconds}s';
  }

  @override
  String get coreNovelPhaseWaiting => 'Waiting for the download link';

  @override
  String coreNovelPluginChanged(String plugin) {
    return 'The installed file of $plugin changed. Reinstall the plugin.';
  }

  @override
  String coreNovelPluginLoadFailed(String reason) {
    return 'The plugin could not be loaded: $reason';
  }

  @override
  String coreNovelPluginUnsupported(String reason) {
    return 'This plugin is not supported ($reason).';
  }

  @override
  String get coreNovelSourceMissing =>
      'This novel\'s source isn\'t installed. Add its plugin again in Sources.';

  @override
  String get coreOnboardingAddRepository => 'Add a repository';

  @override
  String get coreOnboardingAllowNotifications => 'Allow notifications';

  @override
  String get coreOnboardingAllowNotificationsDetail =>
      'Get an alert when new chapters are found';

  @override
  String get coreOnboardingAutoUpdates => 'Auto updates';

  @override
  String get coreOnboardingAutoUpdatesIos =>
      'Runs in the background when iOS allows';

  @override
  String get coreOnboardingAutoUpdatesOther =>
      'Runs in the background when the system allows';

  @override
  String get coreOnboardingBackupRestored => 'Backup restored';

  @override
  String get coreOnboardingBackupSheet => 'Backup and restore';

  @override
  String get coreOnboardingBatteryUsage => 'Background battery usage';

  @override
  String get coreOnboardingBatteryUsageDetail =>
      'Avoid interruptions to long-running library updates, downloads, and backup restores.';

  @override
  String get coreOnboardingCheckForChapters => 'Check for new chapters';

  @override
  String get coreOnboardingContinue => 'Continue';

  @override
  String get coreOnboardingDarkTheme => 'Dark theme';

  @override
  String get coreOnboardingDoneFootnote =>
      'Everything here can be changed later in Settings.';

  @override
  String coreOnboardingDoneMessage(String appName) {
    return 'Find your next story in Browse, and $appName keeps your place in every one.';
  }

  @override
  String get coreOnboardingDoneTitle => 'You\'re all set';

  @override
  String get coreOnboardingFeatureLibraryDetail =>
      'New chapters arrive on their own, synced with your trackers.';

  @override
  String get coreOnboardingFeatureLibraryTitle => 'A library that keeps up';

  @override
  String get coreOnboardingFeatureReaderDetail =>
      'Paged or long strip, right to left or webtoon.';

  @override
  String get coreOnboardingFeatureReaderTitle => 'A reader made for manga';

  @override
  String get coreOnboardingFeatureSourcesDetail =>
      'Browse and search hundreds of sources at once.';

  @override
  String get coreOnboardingFeatureSourcesTitle => 'Every source in one place';

  @override
  String get coreOnboardingFindRepositories => 'Find repositories';

  @override
  String get coreOnboardingGetStarted => 'Get started';

  @override
  String get coreOnboardingInstallAppsPermission => 'Install apps permission';

  @override
  String get coreOnboardingInstallAppsPermissionDetail =>
      'To install source extensions.';

  @override
  String get coreOnboardingLibraryFootnote =>
      'Backups bring your categories, reading history and tracking along too.';

  @override
  String get coreOnboardingLibraryMessage =>
      'Coming from Tachiyomi, Mihon or TachiyomiJ2K? Restore a backup and pick up where you left off.';

  @override
  String get coreOnboardingLibraryTitle => 'Bring your library';

  @override
  String get coreOnboardingLightTheme => 'Light theme';

  @override
  String coreOnboardingListsAdded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count added',
    );
    return '$_temp0';
  }

  @override
  String coreOnboardingMangaCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count manga',
    );
    return '$_temp0';
  }

  @override
  String coreOnboardingMangaInLibrary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count manga in your library',
    );
    return '$_temp0';
  }

  @override
  String get coreOnboardingModeDark => 'Dark';

  @override
  String get coreOnboardingModeLight => 'Light';

  @override
  String get coreOnboardingModeSystem => 'System';

  @override
  String get coreOnboardingNoRepositories =>
      'No extension repositories yet. Add one by pasting its URL.';

  @override
  String get coreOnboardingNotificationsOff => 'Notifications off';

  @override
  String get coreOnboardingNotificationsOffDetail =>
      'Turn them on in the Settings app';

  @override
  String get coreOnboardingNotificationsOn => 'Notifications on';

  @override
  String get coreOnboardingNotificationsOnDetail =>
      'You\'ll hear about new chapters';

  @override
  String get coreOnboardingRestoreBackup => 'Restore a backup';

  @override
  String get coreOnboardingRowLibrary => 'Library';

  @override
  String get coreOnboardingRowTheme => 'Theme';

  @override
  String get coreOnboardingRowUpdates => 'Updates';

  @override
  String get coreOnboardingSkip => 'Skip';

  @override
  String get coreOnboardingSkipSetup => 'Skip setup';

  @override
  String get coreOnboardingSkipSetupHint =>
      'Opens the app with the default settings';

  @override
  String get coreOnboardingSourceLists => 'Source lists';

  @override
  String get coreOnboardingSourcesFootnote =>
      'Install the sources you want from Browse → Sources. Lists can also be added later in Settings → Sources.';

  @override
  String coreOnboardingSourcesMessage(String appName) {
    return 'Sources are the sites $appName reads manga from, and source lists say where to find them.';
  }

  @override
  String get coreOnboardingSourcesSheet => 'Sources';

  @override
  String get coreOnboardingSourcesTitle => 'Add sources';

  @override
  String get coreOnboardingStartFresh => 'Start fresh';

  @override
  String get coreOnboardingStartFreshDetail =>
      'Find something new to read in Browse';

  @override
  String get coreOnboardingStartReading => 'Start reading';

  @override
  String get coreOnboardingStartingFresh => 'Starting fresh';

  @override
  String coreOnboardingStep(int current, int count) {
    return 'Step $current of $count';
  }

  @override
  String get coreOnboardingTachibkFile =>
      'A .tachibk file from Tachiyomi, Mihon or J2K';

  @override
  String get coreOnboardingThemeMessage =>
      'Pick a look. It changes right away, and you can switch any time in Settings → Appearance.';

  @override
  String get coreOnboardingThemeTitle => 'Make it yours';

  @override
  String get coreOnboardingUpdatesFootnote =>
      'Library updates can be fine-tuned in Settings → Library.';

  @override
  String coreOnboardingUpdatesMessage(String appName) {
    return '$appName can check your library for new chapters and let you know when they arrive.';
  }

  @override
  String get coreOnboardingUpdatesTitle => 'Stay up to date';

  @override
  String get coreOnboardingWelcomeTo => 'Welcome to';

  @override
  String get coreOpdsNotACatalog =>
      'This address did not return an OPDS catalog.';

  @override
  String coreOpdsUnreadable(String reason) {
    return 'The catalog could not be read: $reason';
  }

  @override
  String coreP2pNext(String provider) {
    return 'Trying the next $provider stream…';
  }

  @override
  String get coreP2pRetrying => 'No peers yet · retrying…';

  @override
  String corePageOf(int current, int count) {
    return 'Page $current of $count';
  }

  @override
  String corePart(String number) {
    return 'Part $number';
  }

  @override
  String get corePdfFitPage => 'Fit page';

  @override
  String get corePdfFitWidth => 'Fit width';

  @override
  String get corePlaceholderMessage => 'Coming in a later phase.';

  @override
  String get corePlayAsk => 'Always ask';

  @override
  String get corePlayAskDetail => 'Opens Where to watch every time';

  @override
  String get corePlayBest => 'Play the best stream';

  @override
  String get corePlayBestDetail =>
      'Starts the best stream from your sources and add-ons';

  @override
  String get corePlayLastSource => 'Continue with last source';

  @override
  String get corePlayLastSourceDetail =>
      'Plays from the source you last watched this title on; asks when there is none';

  @override
  String get coreQuickContinueReading => 'Continue reading';

  @override
  String get coreQuickToday => 'Today';

  @override
  String get coreReadSyncAlways => 'Always';

  @override
  String get coreReadSyncAsk => 'Ask';

  @override
  String get coreReadSyncNever => 'Never';

  @override
  String coreRepoEntryIncomplete(String name) {
    return 'The entry $name lacks id, file or sha256.';
  }

  @override
  String get coreRepoMangaIndex =>
      'This is a manga extension index, not a media repository.';

  @override
  String get coreRepoNoPlugins =>
      'This is not a plugin repository: no entry has an id and a url.';

  @override
  String get coreRepoNotJson => 'The repository index is not JSON.';

  @override
  String coreRepoNotMedia(String format) {
    return 'Not a media repository: expected a media.json array or $format.';
  }

  @override
  String get coreRepoNotPlugins =>
      'The repository index is not a plugins.json array.';

  @override
  String get coreRestore => 'Restore';

  @override
  String coreRollingBehind(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters back',
      one: 'Chapter just read',
    );
    return '$_temp0';
  }

  @override
  String coreRollingSummary(int ahead, int behind) {
    return 'Keep $ahead ahead · delete $behind behind';
  }

  @override
  String get coreScanQrCode => 'Scan QR code';

  @override
  String get coreScoreFormatPoint10 => '10 point';

  @override
  String get coreScoreFormatPoint100 => '100 point';

  @override
  String get coreScoreFormatPoint10Decimal => '10 point decimal';

  @override
  String get coreScoreFormatPoint3 => '3 smileys';

  @override
  String get coreScoreFormatPoint5 => '5 stars';

  @override
  String get coreSearchInLibrary => 'In your library';

  @override
  String get coreSearchMovies => 'Movies';

  @override
  String get coreSearchShows => 'TV shows';

  @override
  String coreSeason(int number) {
    return 'Season $number';
  }

  @override
  String coreSeasonOf(int number, int total) {
    return 'Season $number of $total';
  }

  @override
  String get coreSeasonOther => 'Other';

  @override
  String get coreSeasonSpecials => 'Specials';

  @override
  String coreSection(String number) {
    return 'Section $number';
  }

  @override
  String coreServerAnswered(int status) {
    return 'The server answered $status';
  }

  @override
  String coreServerAnsweredStatus(int status) {
    return 'The server answered $status.';
  }

  @override
  String get coreServerDidNotAnswer => 'The server didn\'t answer.';

  @override
  String get coreServerNotAnswering => 'The server isn\'t answering.';

  @override
  String get coreSetupAddLink => 'Add link';

  @override
  String get coreSetupLanguages => 'Languages';

  @override
  String get coreSetupSignIn => 'Sign in';

  @override
  String coreSetupSource(String id) {
    return 'Source $id';
  }

  @override
  String get coreSetupWhyInstaller => 'Android asks once for each';

  @override
  String get coreSetupWhyNotFinished => 'Didn\'t finish';

  @override
  String get coreSetupWhyPlatform => 'This device can\'t run it';

  @override
  String get coreSetupWhySecret => 'Needs its private link on this device';

  @override
  String get coreSetupWhySignIn => 'Sign in to use it here';

  @override
  String get coreSetupWhyUnknown => 'Made for a newer version of Yorin';

  @override
  String get coreShare => 'Share';

  @override
  String coreSiteBrowserCheck(String address) {
    return 'Blocked by a browser check at $address';
  }

  @override
  String coreSiteRefused(String site) {
    return '$site refused the request.';
  }

  @override
  String coreSizeBytes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count bytes',
    );
    return '$_temp0';
  }

  @override
  String get coreSizeZero => 'Zero KB';

  @override
  String get coreSkipEnding => 'Skip Ending';

  @override
  String get coreSkipOpening => 'Skip Opening';

  @override
  String get coreSkipRecap => 'Skip Recap';

  @override
  String get coreSourceBlocked =>
      'This site blocks the app on your network. Try DNS over HTTPS or another network.';

  @override
  String coreSourceChallengeDismissed(String site) {
    return '$site wants a site check. Open it in WebView to continue.';
  }

  @override
  String get coreSourceEmptyCheckInWebView =>
      'No results. Check the site in WebView; if it works there, report the source.';

  @override
  String get coreSourceNoCover => 'The source gave no cover';

  @override
  String get coreSourceNoImage => 'The source gave no image';

  @override
  String get coreSourceNothingLoaded => 'Nothing loaded';

  @override
  String coreSourceRateLimited(int seconds) {
    return 'Too many requests. Try again in $seconds s.';
  }

  @override
  String get coreStartReading => 'Start reading';

  @override
  String get coreSuwayomiInvalidAddress =>
      'That doesn\'t look like a server address.';

  @override
  String coreSuwayomiNotFound(int status) {
    return 'No Suwayomi server answered at this address (HTTP $status).';
  }

  @override
  String get coreSuwayomiRemoved =>
      'This Suwayomi server was removed. Add it again in Sources › Your servers & folders.';

  @override
  String coreSuwayomiServerSaid(String message) {
    return 'The Suwayomi server said: $message';
  }

  @override
  String get coreSuwayomiUnauthorized =>
      'Wrong username or password (or the server needs them).';

  @override
  String get coreSwitchDailyGoal => 'Daily chapter goal';

  @override
  String get coreSwitchEnglishTitles => 'English titles';

  @override
  String get coreSwitchMedia => 'Anime, Movies & TV';

  @override
  String get coreSwitchMoreLikeThis => 'More like this on series pages';

  @override
  String get coreSwitchNovels => 'Books';

  @override
  String get coreSwitchReaderNote => 'Chapters-today note in the reader';

  @override
  String get coreSwitchSeriesScoreAndNotes => 'Score & notes on series pages';

  @override
  String get coreTabBrowse => 'Browse';

  @override
  String get coreTabLibrary => 'Library';

  @override
  String get coreTabRecents => 'Recents';

  @override
  String get coreTabSearch => 'Search';

  @override
  String get coreTabSettings => 'Settings';

  @override
  String get coreTabUpdates => 'Updates';

  @override
  String get coreTheSite => 'The site';

  @override
  String get coreThemeChocolateStrawberries => 'Chocolate strawberries';

  @override
  String get coreThemeDark => 'Dark';

  @override
  String get coreThemeFlatLime => 'Flat lime';

  @override
  String get coreThemeLavender => 'Lavender';

  @override
  String get coreThemeLimeTime => 'Lime time';

  @override
  String get coreThemeMidnightDusk => 'Midnight dusk';

  @override
  String get coreThemeSapphireDusk => 'Sapphire dusk';

  @override
  String get coreThemeSpringBlossom => 'Spring blossom';

  @override
  String get coreThemeStrawberryDaiquiri => 'Strawberry daiquiri';

  @override
  String get coreThemeTealTurquoise => 'Teal & turquoise';

  @override
  String get coreThemeTokyoLight => 'Tokyo light';

  @override
  String get coreThemeTokyoNight => 'Tokyo night';

  @override
  String get coreThemeViolet => 'Violet';

  @override
  String get coreThemeWhite => 'White';

  @override
  String get coreThemeYang => 'Yang';

  @override
  String get coreThemeYin => 'Yin';

  @override
  String get coreThisDevice => 'This device';

  @override
  String coreTimeLeftAboutHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'about $count h left',
    );
    return '$_temp0';
  }

  @override
  String coreTimeLeftHoursMinutes(int hours, int minutes) {
    return '$hours h $minutes min left';
  }

  @override
  String coreTimeLeftInChapter(String percent, String timeLeft) {
    return '$percent · $timeLeft in chapter';
  }

  @override
  String coreTimeLeftMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count min left',
    );
    return '$_temp0';
  }

  @override
  String get coreTimeLeftUnderMinute => 'under 1 min left';

  @override
  String get coreTrackStatusCompleteList => 'Complete list';

  @override
  String get coreTrackStatusCompleted => 'Completed';

  @override
  String get coreTrackStatusConsidering => 'Considering';

  @override
  String get coreTrackStatusCurrentlyReading => 'Currently reading';

  @override
  String get coreTrackStatusDropped => 'Dropped';

  @override
  String get coreTrackStatusOnHold => 'On hold';

  @override
  String get coreTrackStatusOnHoldList => 'On hold list';

  @override
  String get coreTrackStatusPaused => 'Paused';

  @override
  String get coreTrackStatusPlanToRead => 'Plan to read';

  @override
  String get coreTrackStatusReading => 'Reading';

  @override
  String get coreTrackStatusReadingList => 'Reading list';

  @override
  String get coreTrackStatusRereading => 'Rereading';

  @override
  String get coreTrackStatusUnfinishedList => 'Unfinished list';

  @override
  String get coreTrackStatusUnread => 'Unread';

  @override
  String get coreTrackStatusWantToRead => 'Want to read';

  @override
  String get coreTrackStatusWishList => 'Wish list';

  @override
  String coreTrackStepExchangingCode(String tracker) {
    return 'Exchanging the $tracker login code for a token';
  }

  @override
  String coreTrackStepExchangingLogin(String tracker) {
    return 'Exchanging the $tracker login';
  }

  @override
  String coreTrackStepLoading(String tracker) {
    return 'Loading $tracker';
  }

  @override
  String coreTrackStepLoadingCollection(String tracker) {
    return 'Loading your $tracker collection';
  }

  @override
  String coreTrackStepLoadingList(String tracker) {
    return 'Loading your $tracker list';
  }

  @override
  String coreTrackStepLoadingMangaList(String tracker) {
    return 'Loading your $tracker manga list';
  }

  @override
  String coreTrackStepLoadingNovelList(String tracker) {
    return 'Loading your $tracker novel list';
  }

  @override
  String coreTrackStepLoadingProfile(String tracker) {
    return 'Loading your $tracker profile';
  }

  @override
  String coreTrackStepLoadingRating(String tracker) {
    return 'Loading your $tracker rating';
  }

  @override
  String coreTrackStepLoggingIn(String tracker) {
    return 'Logging in to $tracker';
  }

  @override
  String coreTrackStepRefreshingLogin(String tracker) {
    return 'Refreshing the $tracker login';
  }

  @override
  String coreTrackStepSearching(String tracker) {
    return 'Searching $tracker';
  }

  @override
  String coreTrackStepTalkingTo(String tracker) {
    return 'Talking to $tracker';
  }

  @override
  String coreTrackStepUpdating(String tracker) {
    return 'Updating $tracker';
  }

  @override
  String coreTrackSyncFailed(String trackers) {
    return 'Couldn\'t sync to $trackers';
  }

  @override
  String coreTrackSynced(String trackers, String chapter) {
    return 'Synced to $trackers · ch $chapter';
  }

  @override
  String get coreTrackerAniListNotAdded => 'AniList did not add the entry.';

  @override
  String coreTrackerBrowserFailed(String tracker) {
    return 'Couldn\'t open the browser for $tracker.';
  }

  @override
  String coreTrackerCloudflare(String tracker, int status) {
    return '$tracker returned a Cloudflare check (HTTP $status). Try again later.';
  }

  @override
  String get coreTrackerComickScopeOffline =>
      'Comick needs permission for ongoing synchronisation. Allow it and try again.';

  @override
  String get coreTrackerComickScopeWrite =>
      'Comick needs permission to add and remove series in your library. Allow it and try again.';

  @override
  String get coreTrackerComickSession =>
      'Comick login did not match this session. Try again from Settings.';

  @override
  String get coreTrackerEnterServer => 'Enter the server address.';

  @override
  String get coreTrackerHardcoverNoUser =>
      'Hardcover didn\'t say who this token belongs to. Does it have the read:me scope?';

  @override
  String get coreTrackerHardcoverNotAdded => 'Hardcover didn\'t add the book.';

  @override
  String get coreTrackerHardcoverPasteToken =>
      'Paste your Hardcover API token.';

  @override
  String get coreTrackerHardcoverTokenNoAccess =>
      'Hardcover refused this token. Make a new token with library access at hardcover.app/account/api.';

  @override
  String get coreTrackerHardcoverTokenRefused =>
      'Hardcover didn\'t accept that token. Check that you copied all of it, and that it hasn\'t expired.';

  @override
  String get coreTrackerHardcoverUnexpected =>
      'Hardcover sent something unexpected.';

  @override
  String get coreTrackerHikkaNoLink => 'Hikka sent a title without a link.';

  @override
  String get coreTrackerHikkaNoReference =>
      'Hikka did not return a login reference.';

  @override
  String get coreTrackerHikkaNoTitle =>
      'This Hikka link has no title in it. Link it again.';

  @override
  String coreTrackerHttpStatus(String tracker, int status) {
    return '$tracker returned HTTP $status.';
  }

  @override
  String coreTrackerHttpStatusDetail(
    String tracker,
    int status,
    String detail,
  ) {
    return '$tracker returned HTTP $status: $detail';
  }

  @override
  String coreTrackerHttpStatusPlain(String tracker, int status) {
    return '$tracker returned HTTP $status';
  }

  @override
  String get coreTrackerKavitaEnterKey => 'Enter your Kavita API key.';

  @override
  String get coreTrackerKavitaKeyRefused =>
      'Kavita did not accept that API key.';

  @override
  String get coreTrackerKavitaNoSeries =>
      'This Kavita link has no series in it.';

  @override
  String get coreTrackerKavitaNoToken => 'Kavita didn\'t return a token.';

  @override
  String get coreTrackerKitsuNoEntry =>
      'Kitsu didn\'t return the new list entry.';

  @override
  String get coreTrackerKitsuNoSearchKey =>
      'Kitsu didn\'t return a search key.';

  @override
  String coreTrackerLoginExpired(String tracker) {
    return '$tracker login expired. Log in again in Settings → Tracking.';
  }

  @override
  String coreTrackerLoginFailed(String tracker, String reason) {
    return '$tracker login failed. $reason';
  }

  @override
  String get coreTrackerMalCodeRefused =>
      'MyAnimeList refused the login code (HTTP 401). Try logging in again.';

  @override
  String coreTrackerMalLoginRefused(String reason) {
    return 'MyAnimeList refused the login: $reason';
  }

  @override
  String coreTrackerMalNoUserName(String reason) {
    return 'Logged in to MyAnimeList, but your user name couldn\'t be loaded. $reason';
  }

  @override
  String get coreTrackerMalStartAgain =>
      'Start the MyAnimeList login again from Settings.';

  @override
  String get coreTrackerMalUnexpectedLogin =>
      'MyAnimeList sent an unexpected login response.';

  @override
  String get coreTrackerMangaBakaSession =>
      'MangaBaka login did not match this session. Try again from Settings.';

  @override
  String get coreTrackerMangaUpdatesNoSession =>
      'MangaUpdates didn\'t return a session.';

  @override
  String coreTrackerNoAppRegistration(String tracker) {
    return '$tracker has no app registration in this build.';
  }

  @override
  String coreTrackerNoAuthCode(String tracker) {
    return '$tracker did not return an authorization code.';
  }

  @override
  String coreTrackerNoClientId(String tracker) {
    return '$tracker has no client id in this build.';
  }

  @override
  String coreTrackerNoProfile(String tracker) {
    return '$tracker didn\'t return your profile.';
  }

  @override
  String coreTrackerNoToken(String tracker) {
    return '$tracker did not return a token.';
  }

  @override
  String coreTrackerNoUser(String tracker) {
    return '$tracker didn\'t return your user.';
  }

  @override
  String coreTrackerNoUserName(String tracker) {
    return '$tracker didn\'t return your user name.';
  }

  @override
  String get coreTrackerNotLoggedIn =>
      'Log in to this tracker in Settings → Tracking first.';

  @override
  String get coreTrackerNotServerAddress => 'That is not a server address.';

  @override
  String coreTrackerOwnSource(String tracker) {
    return '$tracker links to the titles of its own source.';
  }

  @override
  String coreTrackerRateLimited(String tracker) {
    return '$tracker is busy (too many requests). Try again in a minute.';
  }

  @override
  String coreTrackerRefusedCredentials(String tracker) {
    return '$tracker refused that username and password.';
  }

  @override
  String coreTrackerRefusedRequest(String tracker, int status) {
    return '$tracker refused the request (HTTP $status).';
  }

  @override
  String coreTrackerReturnedError(String tracker) {
    return '$tracker returned an error.';
  }

  @override
  String coreTrackerScoreSteps(int step) {
    return 'Steps of $step';
  }

  @override
  String coreTrackerSearchHttpStatus(String tracker, int status) {
    return '$tracker search returned HTTP $status.';
  }

  @override
  String get coreTrackerShikimoriNoUser => 'Failed to get Shikimori user data.';

  @override
  String coreTrackerStepFailed(String step, String reason) {
    return '$step failed. $reason';
  }

  @override
  String coreTrackerStepUnexpected(String step, String tracker) {
    return '$step failed. $tracker sent an unexpected response.';
  }

  @override
  String get coreTrackerSuwayomiNotFound =>
      'Suwayomi could not find that title.';

  @override
  String coreTrackerUnexpectedAnswer(String tracker) {
    return '$tracker sent something unexpected.';
  }

  @override
  String coreTrackerUnexpectedResponse(String tracker) {
    return '$tracker sent an unexpected response.';
  }

  @override
  String get coreTrackingTitle => 'Tracking';

  @override
  String get coreTryAgain => 'Try again';

  @override
  String get coreTvHome => 'Home';

  @override
  String get coreTvSources => 'Sources';

  @override
  String coreTvTransferLogInAgain(String trackers) {
    return 'Log in to $trackers again on the TV.';
  }

  @override
  String get coreUnknownError => 'unknown error';

  @override
  String get coreUnknownSource => 'Unknown source';

  @override
  String coreVolume(String number) {
    return 'Volume $number';
  }

  @override
  String get coreWebCheckPassed => 'Check passed';

  @override
  String get coreWebCompleteCheck => 'Complete the check on the page';

  @override
  String get coreWebForward => 'Forward';

  @override
  String get coreWebOpenInSafari => 'Open in Safari';

  @override
  String get coreWebReload => 'Reload';

  @override
  String get coreWeekdayShortFri => 'Fri';

  @override
  String get coreWeekdayShortMon => 'Mon';

  @override
  String get coreWeekdayShortSat => 'Sat';

  @override
  String get coreWeekdayShortSun => 'Sun';

  @override
  String get coreWeekdayShortThu => 'Thu';

  @override
  String get coreWeekdayShortTue => 'Tue';

  @override
  String get coreWeekdayShortWed => 'Wed';

  @override
  String get coreWelcomeAttention => 'Needs your attention';

  @override
  String get coreWelcomeCameWithYou => 'Everything came with you';

  @override
  String get coreWelcomeCameWithYouPartly => 'What came with you';

  @override
  String coreWelcomeCountDownloads(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count downloaded files',
    );
    return '$_temp0';
  }

  @override
  String coreWelcomeCountExtensions(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count extensions',
    );
    return '$_temp0';
  }

  @override
  String coreWelcomeCountSettings(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count settings',
    );
    return '$_temp0';
  }

  @override
  String get coreWelcomeKept => 'Your old data was kept untouched.';

  @override
  String get coreWelcomeKeptWithBackup =>
      'Your old data was kept untouched, and a backup was made before anything moved.';

  @override
  String get coreWelcomeMissingBody =>
      'If anything from the old app didn\'t come across, tell us and we\'ll sort it out.';

  @override
  String get coreWelcomeMissingTitle => 'Something missing?';

  @override
  String get coreWelcomeReport => 'Tell us on Discord';

  @override
  String get coreWelcomeSubtitleAndroid =>
      'Yorin has been rebuilt from the ground up as one app for iPhone and Android, with the same design and features on both. It is no longer built on top of Mihon.';

  @override
  String get coreWelcomeSubtitleIos =>
      'Yorin has been rebuilt and is now the same app on iPhone and Android, with the same design and features on both.';

  @override
  String get coreWhatsNew => 'What\'s new';

  @override
  String get coreWhatsNewChangeLater =>
      'You can change these later in Settings.';

  @override
  String coreWhatsNewIn(String appName) {
    return 'What\'s new in $appName';
  }

  @override
  String get coreWhatsNewStartWatching => 'Start watching';

  @override
  String get coreWhatsNewTurnOnOrOff => 'TURN ON OR OFF';

  @override
  String coreWhatsNewVersionDate(String version, String date) {
    return 'Version $version · $date';
  }

  @override
  String get coreYorinAccount => 'Yorin account';

  @override
  String get detailsAdd => 'Add';

  @override
  String get detailsAddToLibrary => 'Add to library';

  @override
  String detailsAgoHours(int count) {
    return '$count h ago';
  }

  @override
  String get detailsAgoJustNow => 'just now';

  @override
  String detailsAgoMinutes(int count) {
    return '$count min ago';
  }

  @override
  String get detailsAllRead => 'All read';

  @override
  String get detailsAnotherDevice => 'another device';

  @override
  String get detailsCancelDownload => 'Cancel download';

  @override
  String get detailsCategoriesTitle => 'Categories';

  @override
  String detailsCategoryAndMore(String category, int count) {
    return '$category +$count';
  }

  @override
  String get detailsCategoryName => 'Name';

  @override
  String detailsChapterNumber(String number) {
    return 'Chapter $number';
  }

  @override
  String get detailsChapterOpenHint => 'Opens the chapter';

  @override
  String detailsChapterPage(int page) {
    return 'Page $page';
  }

  @override
  String get detailsChapterSettingsTitle => 'Chapter settings';

  @override
  String detailsChaptersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
      one: '1 chapter',
    );
    return '$_temp0';
  }

  @override
  String detailsChaptersShownOf(int shown, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$shown of $total chapters',
      one: '$shown of 1 chapter',
    );
    return '$_temp0';
  }

  @override
  String get detailsClearFilters => 'Clear filters';

  @override
  String get detailsCollapsed => 'Collapsed';

  @override
  String detailsContinueChapter(String number) {
    return 'Continue Ch. $number';
  }

  @override
  String detailsContinueFromPage(int page, String device, String time) {
    return 'Continue from page $page · $device · $time';
  }

  @override
  String get detailsCreate => 'Create';

  @override
  String get detailsCustomizePage => 'Customize page…';

  @override
  String detailsDateDayFirst(String month, int day, String year) {
    return '$day $month $year';
  }

  @override
  String detailsDateMonthFirst(String month, int day, String year) {
    return '$month $day, $year';
  }

  @override
  String get detailsDefaultSettingsUpdated =>
      'Updated default chapter settings';

  @override
  String get detailsDeleteDownload => 'Delete download';

  @override
  String get detailsDeletesDownloadHint => 'Deletes the download';

  @override
  String get detailsDescriptionLess => 'Less';

  @override
  String get detailsDescriptionMore => 'More';

  @override
  String get detailsDisplayChapterNumber => 'Chapter number';

  @override
  String get detailsDisplayShow => 'Show';

  @override
  String get detailsDisplaySourceTitle => 'Source title';

  @override
  String get detailsDownload => 'Download';

  @override
  String get detailsDownloadAll => 'All';

  @override
  String get detailsDownloadFailedRetry => 'Download failed, retry';

  @override
  String get detailsDownloadNextChapter => 'Next chapter';

  @override
  String detailsDownloadNextChapters(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Next $count chapters',
      one: 'Next chapter',
    );
    return '$_temp0';
  }

  @override
  String get detailsDownloadQueuedCancel => 'Queued, cancel download';

  @override
  String get detailsDownloadUnread => 'Unread';

  @override
  String detailsDownloadedCount(int count) {
    return '$count downloaded';
  }

  @override
  String get detailsDownloadingCancel => 'Downloading, cancel download';

  @override
  String detailsDownloadingChapters(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Downloading $count chapters',
      one: 'Downloading 1 chapter',
    );
    return '$_temp0';
  }

  @override
  String get detailsDuplicateAddAnyway => 'Add anyway';

  @override
  String detailsDuplicateMessage(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'You have entries in your library with the same name',
      one: 'You have an entry in your library with the same name',
    );
    return '$_temp0';
  }

  @override
  String get detailsDuplicateMigrate => 'Migrate';

  @override
  String get detailsDuplicateShowEntry => 'Show entry';

  @override
  String get detailsDuplicateTitle => 'Already in library?';

  @override
  String get detailsEditAddGenre => 'Add genre';

  @override
  String get detailsEditArtist => 'Artist';

  @override
  String get detailsEditAuthor => 'Author';

  @override
  String get detailsEditCategories => 'Edit categories';

  @override
  String get detailsEditChooseFromFiles => 'Choose from Files';

  @override
  String get detailsEditChooseFromPhotos => 'Choose from Photos';

  @override
  String get detailsEditCover => 'Cover';

  @override
  String get detailsEditDetailsHeader => 'Details';

  @override
  String get detailsEditGenres => 'Genres';

  @override
  String get detailsEditNoDescription => 'No description';

  @override
  String get detailsEditNoGenres => 'No genres';

  @override
  String detailsEditRemoveGenre(String genre) {
    return 'Remove $genre';
  }

  @override
  String get detailsEditResetCover => 'Reset cover';

  @override
  String detailsEditResetFooter(String origin) {
    String _temp0 = intl.Intl.selectLogic(origin, {
      'local': 'the local files',
      'other': 'the source',
    });
    return 'Brings back the title, authors, status, description and genres from $_temp0.';
  }

  @override
  String get detailsEditResetToSource => 'Reset to source info';

  @override
  String get detailsEditStatus => 'Status';

  @override
  String detailsEditStatusLabel(String status) {
    return 'Status, $status';
  }

  @override
  String get detailsEditTitle => 'Title';

  @override
  String get detailsEditUnknown => 'Unknown';

  @override
  String get detailsExpanded => 'Expanded';

  @override
  String detailsExtensionNotInstalled(String source) {
    return 'The extension for $source is not installed.';
  }

  @override
  String get detailsFilterAll => 'All';

  @override
  String get detailsFilterBookmarked => 'Bookmarked';

  @override
  String get detailsFilterNotBookmarked => 'Not bookmarked';

  @override
  String get detailsFilterRead => 'Read';

  @override
  String get detailsFilterUnread => 'Unread';

  @override
  String get detailsImageErrorTitle => 'Couldn\'t use that image';

  @override
  String get detailsImageUnreadable =>
      'That file isn\'t a picture Yorin can read.';

  @override
  String get detailsInLibrary => 'In library';

  @override
  String detailsJumpToChapter(String number) {
    return 'Jump to Ch. $number';
  }

  @override
  String get detailsMarkAllAsRead => 'Mark all as read';

  @override
  String get detailsMarkAsRead => 'Mark as read';

  @override
  String get detailsMarkAsUnread => 'Mark as unread';

  @override
  String get detailsMarkPreviousAsRead => 'Mark previous as read';

  @override
  String get detailsMigrationTitle => 'Migration';

  @override
  String get detailsMore => 'More';

  @override
  String get detailsNewCategory => 'New category';

  @override
  String get detailsNoChapters => 'No chapters';

  @override
  String get detailsNoChaptersFiltered => 'No chapters match the filters';

  @override
  String get detailsNoChaptersMessage => 'Pull down to check the source again.';

  @override
  String get detailsOpensReaderHint => 'Opens the reader';

  @override
  String detailsPaceHours(int hours) {
    return '~$hours h';
  }

  @override
  String detailsPaceHoursMinutes(int hours, int minutes) {
    return '~$hours h $minutes min';
  }

  @override
  String detailsPaceLeft(String time) {
    return '$time left';
  }

  @override
  String detailsPaceMinutes(int minutes) {
    return '~$minutes min';
  }

  @override
  String get detailsPaceUnderMinute => '<1 min';

  @override
  String detailsPagesLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages left',
      one: '1 page left',
    );
    return '$_temp0';
  }

  @override
  String get detailsQuickUnread => 'Unread';

  @override
  String get detailsRecommendToFriend => 'Recommend to a friend';

  @override
  String detailsRelativeDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days ago',
      one: '1 day ago',
    );
    return '$_temp0';
  }

  @override
  String get detailsRelativeLastMonth => 'last month';

  @override
  String get detailsRelativeLastWeek => 'last week';

  @override
  String get detailsRelativeLastYear => 'last year';

  @override
  String detailsRelativeMonthsAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count months ago',
      one: '1 month ago',
    );
    return '$_temp0';
  }

  @override
  String get detailsRelativeToday => 'today';

  @override
  String detailsRelativeWeeksAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count weeks ago',
      one: '1 week ago',
    );
    return '$_temp0';
  }

  @override
  String detailsRelativeYearsAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count years ago',
      one: '1 year ago',
    );
    return '$_temp0';
  }

  @override
  String get detailsRelativeYesterday => 'yesterday';

  @override
  String get detailsRemoveFromLibrary => 'Remove from library';

  @override
  String get detailsRemovedFromLibrary => 'Removed from library';

  @override
  String get detailsResetToDefault => 'Reset';

  @override
  String get detailsScanlatorsHeader => 'Scanlators';

  @override
  String detailsScanlatorsHidden(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count scanlators hidden',
      one: '1 scanlator hidden',
    );
    return '$_temp0';
  }

  @override
  String get detailsScanlatorsShowAll => 'Show all';

  @override
  String detailsScrubberChapter(String number) {
    return 'Ch. $number';
  }

  @override
  String get detailsSelect => 'Select';

  @override
  String get detailsSelectAll => 'All';

  @override
  String get detailsSelectChapters => 'Select chapters';

  @override
  String detailsSelectedCount(int count) {
    return '$count selected';
  }

  @override
  String get detailsSetAsDefault => 'Set as default';

  @override
  String get detailsSetAsDefaultApplyAll =>
      'Also apply to all entries in my library';

  @override
  String get detailsSetAsDefaultConfirm =>
      'Are you sure you want to save these settings as default?';

  @override
  String get detailsShare => 'Share';

  @override
  String get detailsShareAsImage => 'Share as image';

  @override
  String detailsShareCardPreview(String style) {
    return '$style card preview';
  }

  @override
  String get detailsShareCardPreviewHint =>
      'Swipe left or right to change the look';

  @override
  String detailsShareChapters(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
      one: '1 chapter',
    );
    return '$_temp0';
  }

  @override
  String get detailsShareChaptersTile => 'Chapters';

  @override
  String get detailsShareDescription => 'Description';

  @override
  String get detailsShareFormatPost => 'Post 4:5';

  @override
  String get detailsShareFormatStory => 'Story 9:16';

  @override
  String get detailsShareLatestTile => 'Latest';

  @override
  String get detailsShareLink => 'Share link';

  @override
  String get detailsShareReadOn => 'Read on';

  @override
  String detailsShareReadOnBrand(String brand) {
    return 'Read on $brand';
  }

  @override
  String get detailsShareReadOnCaption => 'READ ON';

  @override
  String detailsShareScoreOf(String tracker) {
    return '$tracker score';
  }

  @override
  String detailsShareScoreOn(String score, String tracker) {
    return '$score on $tracker';
  }

  @override
  String get detailsShareSourceCaption => 'SOURCE';

  @override
  String get detailsShareStyleGlass => 'Dark glass';

  @override
  String get detailsShareStyleMinimal => 'Minimal';

  @override
  String get detailsShareStylePoster => 'Poster';

  @override
  String get detailsShareTrackerScore => 'Tracker score';

  @override
  String get detailsSortByHeader => 'Sort by';

  @override
  String get detailsSortByNumber => 'By chapter number';

  @override
  String get detailsSortBySource => 'By source';

  @override
  String get detailsSortByUploadDate => 'By upload date';

  @override
  String get detailsSortChapters => 'Sort chapters';

  @override
  String get detailsSortFilter => 'Sort and filter chapters';

  @override
  String get detailsSortFilterFiltered => 'Sort and filter chapters, filtered';

  @override
  String get detailsSortNewestFirst => 'Newest first';

  @override
  String get detailsSortOldestFirst => 'Oldest first';

  @override
  String detailsSourceFallbackName(int id) {
    return 'Source $id';
  }

  @override
  String get detailsSourceSettings => 'Source settings';

  @override
  String get detailsSpokenBookmarked => 'bookmarked';

  @override
  String get detailsSpokenDownloadFailed => 'download failed';

  @override
  String get detailsSpokenDownloadQueued => 'download queued';

  @override
  String get detailsSpokenDownloaded => 'downloaded';

  @override
  String detailsSpokenDownloading(int percent) {
    return 'downloading, $percent percent';
  }

  @override
  String get detailsSpokenRead => 'read';

  @override
  String get detailsSpokenUnread => 'unread';

  @override
  String detailsStartChapter(String number) {
    return 'Start Ch. $number';
  }

  @override
  String get detailsStatsAround => 'Around';

  @override
  String get detailsStatsChaptersADay => 'Chapters a day';

  @override
  String get detailsStatsChaptersFinished => 'Chapters finished';

  @override
  String get detailsStatsDaysRead => 'Days read';

  @override
  String get detailsStatsHint => 'Shows your reading stats for this series';

  @override
  String get detailsStatsLastRead => 'Last read';

  @override
  String get detailsStatsPaceFooter =>
      'The pace is the chapters you finished per day, from your first read to your latest.';

  @override
  String get detailsStatsStarted => 'Started';

  @override
  String get detailsStatsTimeRead => 'Time read';

  @override
  String get detailsStatsUnread => 'Unread';

  @override
  String get detailsStatusCancelled => 'Cancelled';

  @override
  String get detailsStatusCompleted => 'Completed';

  @override
  String get detailsStatusLicensed => 'Licensed';

  @override
  String get detailsStatusOnHiatus => 'On hiatus';

  @override
  String get detailsStatusOngoing => 'Ongoing';

  @override
  String get detailsStatusPublishingFinished => 'Publishing finished';

  @override
  String get detailsStatusUnknown => 'Unknown status';

  @override
  String get detailsSuggestions => 'Suggestions';

  @override
  String get detailsSuggestionsBestMatches => 'Best matches';

  @override
  String get detailsSuggestionsBestMatchesSubtitle =>
      'Found by more than one site';

  @override
  String get detailsSuggestionsByRating => 'By rating';

  @override
  String get detailsSuggestionsByVotes => 'By votes';

  @override
  String get detailsSuggestionsCommunity => 'Community and similar titles';

  @override
  String detailsSuggestionsFromSource(String source) {
    return 'From $source';
  }

  @override
  String get detailsSuggestionsFromSourceSubtitle =>
      'Similar titles on this source';

  @override
  String detailsSuggestionsNoMatch(String source) {
    return 'Couldn\'t find this title in $source';
  }

  @override
  String get detailsSuggestionsNoRecommended => 'No recommendations yet';

  @override
  String detailsSuggestionsNothingOn(String source) {
    return 'Nothing similar on $source';
  }

  @override
  String detailsSuggestionsOpenIn(String source) {
    return 'Open in $source';
  }

  @override
  String get detailsSuggestionsOpenInSubtitle => 'This series\' source';

  @override
  String detailsSuggestionsProviderFailed(String provider) {
    return '$provider didn\'t answer';
  }

  @override
  String get detailsSuggestionsProviderMal => 'MAL';

  @override
  String get detailsSuggestionsRecommendations => 'Recommendations';

  @override
  String get detailsSuggestionsRecommended => 'Recommended';

  @override
  String detailsSuggestionsRecommendedBy(String providers) {
    return 'Recommended by $providers';
  }

  @override
  String get detailsSuggestionsRecommendedSubtitle =>
      'AniList, MangaUpdates, MyAnimeList';

  @override
  String get detailsSuggestionsRemembered =>
      'Your choice is remembered for Manga';

  @override
  String get detailsSuggestionsRowFailed => 'Couldn\'t load suggestions';

  @override
  String get detailsSuggestionsSearchAll => 'Search all sources';

  @override
  String get detailsSuggestionsSearchAllSubtitle =>
      'Opens the best match, or the results';

  @override
  String get detailsSuggestionsSearching => 'Searching this source…';

  @override
  String get detailsSuggestionsSeeAll => 'See all';

  @override
  String detailsSuggestionsViewOn(String provider) {
    return 'View on $provider';
  }

  @override
  String get detailsSwipeRead => 'Read';

  @override
  String get detailsSwipeUnbookmark => 'Unbookmark';

  @override
  String get detailsSwipeUnread => 'Unread';

  @override
  String get detailsTitleNotFound => 'Title not found';

  @override
  String get detailsTitleNotFoundMessage =>
      'This link does not say which title to open.';

  @override
  String get detailsTracked => 'Tracked';

  @override
  String detailsTrackedOn(String trackers) {
    return 'Tracked on $trackers';
  }

  @override
  String get detailsTracking => 'Tracking';

  @override
  String get detailsUndo => 'Undo';

  @override
  String detailsUnreadCount(int count) {
    return '$count unread';
  }

  @override
  String get detailsWebView => 'WebView';

  @override
  String dockModeLabel(String name) {
    return 'Mode: $name, double-tap to change';
  }

  @override
  String get downloadsActions => 'Download actions';

  @override
  String get downloadsAfterReading => 'After reading';

  @override
  String get downloadsAhead => 'Download ahead';

  @override
  String downloadsAllSeries(int count) {
    return 'All $count series';
  }

  @override
  String get downloadsAndStorage => 'Downloads and storage';

  @override
  String get downloadsAtOnce => 'Downloads at once';

  @override
  String get downloadsBestAvailable => 'Best available';

  @override
  String get downloadsCaches => 'Caches';

  @override
  String get downloadsCachesFooter =>
      'Images are covers, banners and stills (the new limit applies after a restart). Show info is AniList and ani.zip answers; Stremio is catalogs, meta and streams. They are trimmed to their limits at every start, oldest first. Clearing keeps your downloads.';

  @override
  String get downloadsCancelAll => 'Cancel all';

  @override
  String get downloadsCategoriesAll => 'All';

  @override
  String get downloadsCategoriesFooter =>
      'Included categories download new chapters; excluded ones never do, even when a manga is also in an included category. Include none to download for all categories.';

  @override
  String downloadsCategoriesNot(String names) {
    return 'not $names';
  }

  @override
  String downloadsChapterCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
      one: '1 chapter',
    );
    return '$_temp0';
  }

  @override
  String get downloadsChaptersPerSeries => 'Chapters per series';

  @override
  String get downloadsClearMediaCache => 'Clear media cache';

  @override
  String get downloadsDaysAfterReading => 'Days after reading';

  @override
  String get downloadsDeleteAfterWatching => 'Delete after watching';

  @override
  String get downloadsDeleteAll => 'Delete all';

  @override
  String downloadsDeleteAllOf(String title) {
    return 'Delete all downloads of $title?';
  }

  @override
  String downloadsDeleteAllOfLabel(String title) {
    return 'Delete all downloads of $title';
  }

  @override
  String get downloadsDeleteBehind => 'Delete behind';

  @override
  String get downloadsDeleteChapters => 'Delete chapters';

  @override
  String get downloadsDeleteDaysFooter =>
      'Read chapters are deleted once it\'s been this long since you read them. Checked when the app opens.';

  @override
  String get downloadsDeleteDownloads => 'Delete downloads';

  @override
  String downloadsDeleteSize(String size) {
    return 'Delete $size';
  }

  @override
  String get downloadsDeleteTitleConfirm =>
      'Delete every download of this title?';

  @override
  String get downloadsDisabled => 'Disabled';

  @override
  String get downloadsDownloadedHeader => 'Downloaded';

  @override
  String get downloadsDownloading => 'Downloading';

  @override
  String get downloadsEmptyMessage =>
      'Chapters you download from a series\' page appear here.';

  @override
  String get downloadsEmptyTitle => 'No downloads';

  @override
  String get downloadsExcluded => 'Excluded';

  @override
  String get downloadsExcludedCategories => 'Excluded categories';

  @override
  String get downloadsFailed => 'Download failed';

  @override
  String get downloadsFifthToLast => 'Fifth to last chapter';

  @override
  String get downloadsFilesMissing =>
      'The downloaded files are missing. Delete the download and download it again.';

  @override
  String get downloadsFormat => 'Format';

  @override
  String get downloadsFormatFooter =>
      'Chapters are saved as a folder of images, as the iOS app does. Choose CBZ to save each chapter as one comic archive. Chapters of one source download one at a time; different sources download side by side.';

  @override
  String get downloadsFourthToLast => 'Fourth to last chapter';

  @override
  String get downloadsFrom => 'Download from…';

  @override
  String get downloadsFromAnotherSource => 'Download from another source…';

  @override
  String get downloadsImageCache => 'Image cache';

  @override
  String downloadsInUse(String size) {
    return '$size in use';
  }

  @override
  String get downloadsIncluded => 'Included';

  @override
  String get downloadsKeepAhead => 'Keep ahead';

  @override
  String get downloadsKeepBookmarked => 'Keep bookmarked chapters';

  @override
  String get downloadsLastReadChapter => 'Last read chapter';

  @override
  String get downloadsManager => 'Download manager';

  @override
  String get downloadsNewChapters => 'Download new chapters';

  @override
  String get downloadsNewChaptersFooter =>
      'After a library update, new chapters of library manga in these categories download.';

  @override
  String get downloadsNewUnreadOnly => 'Only download new unread chapters';

  @override
  String get downloadsNewUnreadOnlyInfo =>
      'Skips a new chapter when you already read that chapter number from another scanlator';

  @override
  String downloadsNextUnread(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Next $count unread chapters',
      one: 'Next 1 unread chapter',
    );
    return '$_temp0';
  }

  @override
  String get downloadsNotChosen => 'Not chosen';

  @override
  String get downloadsOnlyOnWifi => 'Only on Wi-Fi';

  @override
  String get downloadsOnlyWhileCharging => 'Only while charging';

  @override
  String get downloadsOptions => 'Download options';

  @override
  String downloadsPageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages',
      one: '1 page',
    );
    return '$_temp0';
  }

  @override
  String get downloadsPagesAtOnce => 'Pages at once';

  @override
  String downloadsPagesProgress(int done, int total) {
    return '$done of $total pages';
  }

  @override
  String get downloadsPause => 'Pause';

  @override
  String get downloadsPauseAll => 'Pause all';

  @override
  String get downloadsPaused => 'Paused';

  @override
  String get downloadsPlay => 'Play';

  @override
  String get downloadsQuality => 'Download quality';

  @override
  String get downloadsQueue => 'Queue';

  @override
  String get downloadsQueueAhead => 'Download ahead for Up next queue';

  @override
  String downloadsQueueFooter(String platform) {
    String _temp0 = intl.Intl.selectLogic(platform, {
      'ios': 'The next unread chapters of each queued series download when the app opens, when the queue changes, and overnight when iOS allows. Downloaded and read chapters are skipped.',
      'other': 'The next unread chapters of each queued series download when the app opens, when the queue changes, and overnight when the system allows. Downloaded and read chapters are skipped.',
    });
    return '$_temp0';
  }

  @override
  String get downloadsQueueHeader => 'Up next queue';

  @override
  String get downloadsRemoveAll => 'Remove all downloads';

  @override
  String get downloadsRemoveAllVideoConfirm => 'Remove all video downloads?';

  @override
  String get downloadsRemoveAllVideoMessage =>
      'Unfinished downloads are cancelled too.';

  @override
  String downloadsRemoveSize(String size) {
    return 'Remove $size';
  }

  @override
  String get downloadsResume => 'Resume';

  @override
  String get downloadsResumeAll => 'Resume all';

  @override
  String get downloadsRolling => 'Rolling downloads';

  @override
  String get downloadsRollingFooter =>
      'While you read a library series, the next unread chapters download and finished ones are deleted, so only a window of chapters stays on the device. Sets \"Download ahead\" and \"Delete after reading\" below.';

  @override
  String get downloadsSaveAsCbz => 'Save chapters as CBZ';

  @override
  String get downloadsSaveSubtitles => 'Save subtitles with downloads';

  @override
  String get downloadsSecondToLast => 'Second to last chapter';

  @override
  String get downloadsSeries => 'Series';

  @override
  String get downloadsSettings => 'Download settings';

  @override
  String get downloadsShowInfoCache => 'Show info cache';

  @override
  String downloadsSizeGb(int count) {
    return '$count GB';
  }

  @override
  String downloadsSizeMb(int count) {
    return '$count MB';
  }

  @override
  String get downloadsSortByTitle => 'Title';

  @override
  String get downloadsSortChapters => 'Chapters';

  @override
  String get downloadsSortSize => 'Size';

  @override
  String get downloadsSourcesAtOnce => 'Sources at once';

  @override
  String downloadsStatusLabel(String status) {
    return 'Download, $status';
  }

  @override
  String get downloadsStorage => 'Storage';

  @override
  String get downloadsStorageFooter =>
      'Largest first. Swipe a series to delete its downloads.';

  @override
  String get downloadsStorageUsed => 'Storage used';

  @override
  String get downloadsStremioCache => 'Stremio cache';

  @override
  String downloadsSummary(String chapters, int count) {
    return '$chapters in $count series';
  }

  @override
  String get downloadsThirdToLast => 'Third to last chapter';

  @override
  String downloadsUnreadCount(int count) {
    return '$count unread';
  }

  @override
  String get downloadsUse => 'Downloads use';

  @override
  String get downloadsVideoEmptyMessage =>
      'Episodes and movies you download from their page appear here.';

  @override
  String get downloadsVideoEmptyTitle => 'No video downloads';

  @override
  String get downloadsVideoFooter =>
      'Downloads keep going in the background. A downloaded episode plays first, also offline; Delete after watching removes it once watched, when the player moves on or closes.';

  @override
  String get downloadsVideoTitle => 'Video downloads';

  @override
  String get downloadsVideoWifiOnly => 'Download only on Wi-Fi';

  @override
  String get downloadsWaiting => 'Waiting';

  @override
  String get downloadsWhenMarkedRead => 'When marked as read';

  @override
  String get downloadsWhileReading => 'While reading';

  @override
  String get downloadsWhileReadingFooter =>
      'Reading a manga in your library downloads its next unread chapters in the background.';

  @override
  String habitsADay(int count) {
    return '$count a day';
  }

  @override
  String get habitsANumber => 'A number';

  @override
  String get habitsAddNote => 'Add note';

  @override
  String get habitsAddSeries => 'Add series';

  @override
  String get habitsAddToQueue => 'Add to binge queue';

  @override
  String get habitsAllCaughtUp => 'All caught up';

  @override
  String habitsAndMore(int count) {
    return 'and $count more';
  }

  @override
  String get habitsAverageSession => 'Average session';

  @override
  String habitsBackTomorrow(String chapters) {
    return '$chapters · back tomorrow';
  }

  @override
  String get habitsBest => 'Best';

  @override
  String habitsBingeDetail(String time, String day) {
    return '$time · $day';
  }

  @override
  String get habitsBingeQueue => 'Binge queue';

  @override
  String get habitsBusiestDay => 'Busiest day';

  @override
  String habitsBusiestDayLine(String day, int count) {
    return 'Busiest day: $day · $count';
  }

  @override
  String get habitsBusiestDays => 'Busiest days';

  @override
  String get habitsBusiestHours => 'Busiest hours';

  @override
  String get habitsByCategory => 'By category';

  @override
  String get habitsByChaptersRead =>
      'By chapters read; no reading time recorded yet.';

  @override
  String get habitsBySource => 'By source';

  @override
  String get habitsByStatus => 'By status';

  @override
  String get habitsByTimeRead => 'By time read.';

  @override
  String get habitsByTracker => 'By tracker';

  @override
  String get habitsCancelReset => 'Cancel reset';

  @override
  String habitsCatchUpNew(int count) {
    return '$count new';
  }

  @override
  String habitsCatchUpNewSince(int count) {
    return '$count new since';
  }

  @override
  String habitsCatchUpStoppedAt(String chapter, String fresh) {
    return 'You stopped at $chapter · $fresh';
  }

  @override
  String habitsCatchUpStoppedAtChapter(String number, String fresh) {
    return 'You stopped at Ch. $number · $fresh';
  }

  @override
  String get habitsCaughtUp => 'Caught up';

  @override
  String habitsCaughtUpOnSeries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Caught up on $count series',
      one: 'Caught up on 1 series',
    );
    return '$_temp0';
  }

  @override
  String get habitsChangePin => 'Change PIN';

  @override
  String get habitsChapter => 'Chapter';

  @override
  String habitsChapterCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
      one: '1 chapter',
    );
    return '$_temp0';
  }

  @override
  String get habitsChapterDone => 'CHAPTER DONE';

  @override
  String habitsChapterNumber(String number) {
    return 'Chapter $number';
  }

  @override
  String get habitsChapters => 'Chapters';

  @override
  String habitsChaptersADay(String rate) {
    return '$rate chapters a day';
  }

  @override
  String habitsChaptersADayCount(int count) {
    return '$count chapters a day';
  }

  @override
  String habitsChaptersADayGoal(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters a day',
      one: '1 chapter a day',
    );
    return '$_temp0';
  }

  @override
  String get habitsChaptersByHour => 'Chapters by hour of day';

  @override
  String get habitsChaptersByWeekday => 'Chapters by day of week';

  @override
  String get habitsChaptersPerWeek => 'Chapters per week';

  @override
  String habitsChaptersPerWeekLast(int count) {
    return 'Chapters per week, last $count weeks';
  }

  @override
  String get habitsChaptersRead => 'Chapters read';

  @override
  String habitsChaptersShort(int count) {
    return '$count ch';
  }

  @override
  String get habitsChoosePin => 'Choose a PIN of 4 to 6 digits';

  @override
  String habitsComparisonValue(String kind, String value, String previous) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'week': '$value, last week $previous',
      'other': '$value, last month $previous',
    });
    return '$_temp0';
  }

  @override
  String get habitsCompleted => 'Completed';

  @override
  String get habitsContinue => 'Continue';

  @override
  String habitsCountdownHoursMinutes(int hours, int minutes) {
    return '$hours h $minutes min';
  }

  @override
  String habitsCountdownMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String get habitsCurrent => 'Current';

  @override
  String get habitsDailyGoal => 'Daily goal';

  @override
  String get habitsDailyGoalDetail =>
      'A number of chapters a day, or a plan from your Binge queue. Shows a small “7/10 today” pill on Library.';

  @override
  String habitsDateMonthDay(String month, int day) {
    return '$month $day';
  }

  @override
  String habitsDateMonthYear(String month, String year) {
    return '$month $year';
  }

  @override
  String habitsDateWeekdayDay(String weekday, int day) {
    return '$weekday $day';
  }

  @override
  String habitsDateWeekdayMonthDay(String weekday, String month, int day) {
    return '$weekday, $month $day';
  }

  @override
  String get habitsDayByDay => 'Day by day';

  @override
  String habitsDayCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String habitsDayStreak(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count-day streak',
      one: '1-day streak',
    );
    return '$_temp0';
  }

  @override
  String habitsDayYear(String day, String year) {
    return '$day, $year';
  }

  @override
  String habitsDaysRead(int read, int total) {
    return '$read of $total days read';
  }

  @override
  String get habitsDefaultCategory => 'Default';

  @override
  String get habitsDismissRecap => 'Dismiss recap';

  @override
  String get habitsDownloaded => 'Downloaded';

  @override
  String habitsDurationDays(int count) {
    return '${count}d';
  }

  @override
  String habitsDurationHours(int count) {
    return '${count}h';
  }

  @override
  String habitsDurationMinutes(int count) {
    return '${count}m';
  }

  @override
  String get habitsEditNote => 'Edit note';

  @override
  String get habitsEnterAgain => 'Enter it again to confirm';

  @override
  String get habitsEnterPinInstead => 'Enter PIN instead';

  @override
  String get habitsEnterPinToKeepReading =>
      'Enter your PIN to keep reading today';

  @override
  String get habitsEnterYourPin => 'Enter your PIN';

  @override
  String get habitsExtraChaptersCount =>
      'Extra chapters still count for history, not for today\'s plan.';

  @override
  String get habitsFavouriteGenres => 'Favourite genres';

  @override
  String habitsFewerChaptersADayFor(String title) {
    return 'Fewer chapters a day for $title';
  }

  @override
  String habitsFiguresOfChapters(int done, int target) {
    return '$done/$target chapters';
  }

  @override
  String habitsFiguresWithTime(String chapters, String time) {
    return '$chapters · $time';
  }

  @override
  String get habitsFinished => 'Finished';

  @override
  String get habitsForgotPin => 'Forgot PIN';

  @override
  String get habitsForgotPinMessage =>
      'The reading lock turns off after 24 hours. Until then it stays on.';

  @override
  String get habitsForgotPinSettingsMessage =>
      'The reading lock turns off after 24 hours, and the PIN is cleared.';

  @override
  String get habitsForgotYourPin => 'Forgot your PIN?';

  @override
  String get habitsFromMyQueue => 'From my queue';

  @override
  String get habitsGotIt => 'Got it';

  @override
  String habitsHeadlineAllCaughtUpOn(String title) {
    return 'All caught up on $title';
  }

  @override
  String habitsHeadlineBiggestSince(String kind, String month) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'week': 'Your biggest week since $month',
      'other': 'Your biggest month since $month',
    });
    return '$_temp0';
  }

  @override
  String habitsHeadlineBiggestYet(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'week': 'Your biggest week yet',
      'other': 'Your biggest month yet',
    });
    return '$_temp0';
  }

  @override
  String habitsHeadlineCaughtUpCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Caught up on $count series',
    );
    return '$_temp0';
  }

  @override
  String habitsHeadlineDaysInARow(int count) {
    return '$count days in a row';
  }

  @override
  String habitsHeadlineEarlyBird(int percent) {
    return 'Early bird: $percent% before 9 AM';
  }

  @override
  String habitsHeadlineExplorer(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Explorer: $count new series',
    );
    return '$_temp0';
  }

  @override
  String habitsHeadlineFinished(String title) {
    return 'Finished $title';
  }

  @override
  String habitsHeadlineHooked(String title, int count) {
    return 'Hooked on $title: $count chapters';
  }

  @override
  String habitsHeadlineNightOwl(int percent) {
    return 'Night owl: $percent% after midnight';
  }

  @override
  String habitsHeadlineQuieter(String kind, int percent) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'week': 'A quieter week: $percent% fewer chapters',
      'other': 'A quieter month: $percent% fewer chapters',
    });
    return '$_temp0';
  }

  @override
  String get habitsHeadlineSevenForSeven =>
      'Seven for seven: you read every day';

  @override
  String habitsHeadlineSummary(String chapters, String series) {
    return '$chapters across $series';
  }

  @override
  String habitsHeadlineUp(String kind, int percent) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'week': 'Up $percent% on last week',
      'other': 'Up $percent% on last month',
    });
    return '$_temp0';
  }

  @override
  String habitsHeadlineWeekend(int percent) {
    return 'Weekend reader: $percent% on Sat & Sun';
  }

  @override
  String get habitsHide => 'Hide';

  @override
  String get habitsHighlights => 'Highlights';

  @override
  String habitsHourOfDay(int hour, String period) {
    String _temp0 = intl.Intl.selectLogic(period, {'am': 'AM', 'other': 'PM'});
    return '$hour $_temp0';
  }

  @override
  String get habitsHowItWorks => 'How reading habits work';

  @override
  String get habitsInLibrary => 'In library';

  @override
  String get habitsInProgress => 'In progress';

  @override
  String habitsInfoFooter(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'other': 'device',
    });
    return 'Your goal, plan and streak sync with your other devices. The PIN stays on this $_temp0, and video is never locked.';
  }

  @override
  String get habitsInsightsEmpty =>
      'Read a few chapters and your habits show up here.';

  @override
  String get habitsIntro =>
      'Optional tools for reading a little every day. Everything here is off until you turn it on.';

  @override
  String habitsKeepReading(String title) {
    return 'Keep reading $title';
  }

  @override
  String habitsLeftToday(int left, int target) {
    return '$left of $target left today';
  }

  @override
  String get habitsLess => 'Less';

  @override
  String get habitsListName => 'Name';

  @override
  String habitsLockChapters(int done, int target) {
    return '$done of $target chapters';
  }

  @override
  String habitsLockFooter(String device) {
    String _temp0 = intl.Intl.selectLogic(device, {
      'iPhone': 'iPhone',
      'other': 'device',
    });
    return 'The lock starts at the next chapter you open, never mid-chapter, and lifts at midnight. Video isn\'t locked. The PIN stays on this $_temp0. Forgot PIN turns the lock off after 24 hours.';
  }

  @override
  String get habitsLockOneChapter => '1 chapter';

  @override
  String habitsLockTurnsOffIn(String time) {
    return 'The lock turns off in $time';
  }

  @override
  String get habitsLongestBinge => 'Longest binge';

  @override
  String get habitsLongestStreak => 'Longest streak';

  @override
  String habitsMeanScore(String score) {
    return 'Mean score $score';
  }

  @override
  String get habitsMinutesAxis => 'min';

  @override
  String get habitsMonthApril => 'April';

  @override
  String get habitsMonthAugust => 'August';

  @override
  String get habitsMonthDecember => 'December';

  @override
  String get habitsMonthFebruary => 'February';

  @override
  String get habitsMonthJanuary => 'January';

  @override
  String get habitsMonthJuly => 'July';

  @override
  String get habitsMonthJune => 'June';

  @override
  String get habitsMonthMarch => 'March';

  @override
  String get habitsMonthMay => 'May';

  @override
  String get habitsMonthNovember => 'November';

  @override
  String get habitsMonthOctober => 'October';

  @override
  String get habitsMonthRecapEyebrow => 'MONTH RECAP';

  @override
  String get habitsMonthSeptember => 'September';

  @override
  String get habitsMonthShortApril => 'Apr';

  @override
  String get habitsMonthShortAugust => 'Aug';

  @override
  String get habitsMonthShortDecember => 'Dec';

  @override
  String get habitsMonthShortFebruary => 'Feb';

  @override
  String get habitsMonthShortJanuary => 'Jan';

  @override
  String get habitsMonthShortJuly => 'Jul';

  @override
  String get habitsMonthShortJune => 'Jun';

  @override
  String get habitsMonthShortMarch => 'Mar';

  @override
  String get habitsMonthShortMay => 'May';

  @override
  String get habitsMonthShortNovember => 'Nov';

  @override
  String get habitsMonthShortOctober => 'Oct';

  @override
  String get habitsMonthShortSeptember => 'Sep';

  @override
  String get habitsMonths => 'Months';

  @override
  String get habitsMore => 'More';

  @override
  String habitsMoreChaptersADayFor(String title) {
    return 'More chapters a day for $title';
  }

  @override
  String habitsMostOftenAround(String hour) {
    return 'Most often around $hour';
  }

  @override
  String get habitsMostRead => 'Most read';

  @override
  String habitsMostlyIn(String part) {
    String _temp0 = intl.Intl.selectLogic(part, {
      'morning': 'morning',
      'afternoon': 'afternoon',
      'evening': 'evening',
      'other': 'night',
    });
    return 'Mostly in the $_temp0';
  }

  @override
  String get habitsMyMonthInManga => 'MY MONTH IN MANGA';

  @override
  String get habitsMyWeekInManga => 'MY WEEK IN MANGA';

  @override
  String get habitsMyYearInManga => 'MY YEAR IN MANGA';

  @override
  String get habitsNew => 'new';

  @override
  String get habitsNewAndFinished => 'New and finished';

  @override
  String get habitsNewList => 'New list';

  @override
  String get habitsNewListEllipsis => 'New list…';

  @override
  String get habitsNewPin => 'New PIN';

  @override
  String get habitsNewTopList => 'New top list';

  @override
  String get habitsNext => 'Next';

  @override
  String get habitsNextInPlan => 'NEXT IN YOUR PLAN';

  @override
  String habitsNextInPlanLabel(String title, int left) {
    return 'Next in your plan: $title, $left left today';
  }

  @override
  String habitsNextInQueue(String title) {
    return 'Next in queue: $title';
  }

  @override
  String get habitsNoChaptersFinished => 'No chapters finished';

  @override
  String get habitsNoChaptersFinishedMessage =>
      'Chapters count when you read to the last page or mark them read.';

  @override
  String habitsNoChaptersIn(String year) {
    return 'No chapters were finished in $year.';
  }

  @override
  String habitsNoChaptersThis(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'week': 'No chapters were read this week.',
      'other': 'No chapters were read this month.',
    });
    return '$_temp0';
  }

  @override
  String get habitsNoPinYet =>
      'The lock is on, but this device has no PIN yet. Set one to unlock reading.';

  @override
  String get habitsNoRecapsMessage =>
      'Read a few chapters and your weekly and monthly recaps show up here.';

  @override
  String get habitsNoRecapsYet => 'No recaps yet';

  @override
  String get habitsNoScore => 'No score';

  @override
  String get habitsNoStatsMessage =>
      'Add manga to your library to see stats about it.';

  @override
  String get habitsNoStatsYet => 'No stats yet';

  @override
  String get habitsNotInTodaysPlan => 'Not in today\'s plan';

  @override
  String get habitsNotStarted => 'Not started';

  @override
  String habitsNoteFooter(int count, int limit) {
    return 'Private: only on your devices. $count/$limit';
  }

  @override
  String get habitsNotePlaceholder => 'A few words for yourself';

  @override
  String get habitsNothingLeftToRead => 'Nothing left to read';

  @override
  String get habitsNothingLeftToday => 'Nothing left today';

  @override
  String get habitsNothingLeftTodayMessage =>
      'Every series in today\'s plan is read or has nothing left.';

  @override
  String get habitsNothingQueued => 'Nothing queued';

  @override
  String get habitsNothingQueuedMessage =>
      'Line up series to binge, one after another.';

  @override
  String get habitsNothingRead => 'Nothing read';

  @override
  String get habitsNothingYet => 'Nothing yet';

  @override
  String get habitsNumberGoalFooter => 'Every chapter you finish counts.';

  @override
  String habitsOfCount(int count) {
    return 'of $count';
  }

  @override
  String get habitsOffFooter =>
      'Turn on Daily goal first; the lock needs a goal. With everything off, nothing about habits shows anywhere in the app.';

  @override
  String get habitsOneChapterADay => '1 chapter a day';

  @override
  String get habitsPaceCaughtUp => 'You\'re caught up';

  @override
  String habitsPaceFinishIn(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'At your pace you\'ll finish in $days days',
      one: 'At your pace you\'ll finish in 1 day',
    );
    return '$_temp0';
  }

  @override
  String get habitsPaceNoEstimate => 'Finish a chapter to get an estimate';

  @override
  String get habitsPartAfternoon => 'Afternoon';

  @override
  String get habitsPartEvening => 'Evening';

  @override
  String get habitsPartMorning => 'Morning';

  @override
  String get habitsPartNight => 'Night';

  @override
  String habitsPastRecapsAppear(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'week': 'Past weeks with reading appear here once they end.',
      'other': 'Past months with reading appear here once they end.',
    });
    return '$_temp0';
  }

  @override
  String get habitsPickUpAgain => 'Pick up again';

  @override
  String get habitsPinDelete => 'Delete';

  @override
  String get habitsPinMono => 'PIN';

  @override
  String get habitsPinsDontMatch => 'The PINs don\'t match. Start again.';

  @override
  String habitsPlanCardLabel(
    int done,
    String chapters,
    String streak,
    int best,
  ) {
    return 'Today $done of $chapters. $streak streak, best $best';
  }

  @override
  String get habitsPlanFooter =>
      'Set chapters a day on each series. Only those chapters count towards today\'s goal, each towards its own series. A series with nothing left to read is skipped.';

  @override
  String habitsPlanPillLabel(int done, String chapters) {
    return '$done of $chapters in today\'s plan';
  }

  @override
  String habitsPlanSummary(int chapters, int series) {
    String _temp0 = intl.Intl.pluralLogic(
      chapters,
      locale: localeName,
      other: '$chapters chapters',
      one: '1 chapter',
    );
    String _temp1 = intl.Intl.pluralLogic(
      series,
      locale: localeName,
      other: '$series series',
      one: '1 series',
    );
    return '$_temp0 from $_temp1';
  }

  @override
  String get habitsQueue => 'Queue';

  @override
  String get habitsQueueFooter =>
      'Add series from their page or by holding a cover in the library. When you finish a series, the reader offers the next one with chapters left.';

  @override
  String get habitsQueueGoalFooter =>
      'Your goal is the chapters a day you set on each series in the Binge queue. Only those chapters count.';

  @override
  String get habitsRate => 'Rate';

  @override
  String habitsReadTodayGoalLabel(String chapters, int goal) {
    return '$chapters read today, goal $goal';
  }

  @override
  String habitsReadTodayLabel(String chapters) {
    return '$chapters read today';
  }

  @override
  String get habitsReading => 'Reading';

  @override
  String get habitsReadingCalendar => 'Reading calendar';

  @override
  String get habitsReadingDone => 'Today\'s reading is done';

  @override
  String get habitsReadingHabits => 'Reading habits';

  @override
  String get habitsReadingInsights => 'Reading insights';

  @override
  String get habitsReadingLock => 'Reading lock';

  @override
  String get habitsReadingLockDetail =>
      'Stops reading once today’s goal is met. Your PIN lets you keep going.';

  @override
  String get habitsReadingProgress => 'Reading progress';

  @override
  String get habitsReadingRecaps => 'Reading recaps';

  @override
  String get habitsReadingRecapsSubtitle => 'Your weeks and months in review';

  @override
  String get habitsReadingTime => 'Reading time';

  @override
  String get habitsReadingTimeFooter =>
      'Time with pages turning; pauses over two minutes and time away don\'t count.';

  @override
  String habitsRecapDayYear(String day, String year) {
    return '$day, $year';
  }

  @override
  String habitsRecapLast(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'week': 'Last week',
      'other': 'Last month',
    });
    return '$_temp0';
  }

  @override
  String habitsRecapMonthYear(String month, String year) {
    return '$month $year';
  }

  @override
  String habitsRecapReady(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'week': 'Your week recap is ready',
      'other': 'Your month recap is ready',
    });
    return '$_temp0';
  }

  @override
  String habitsRecapShareName(String kind, String title) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'week': 'Yorin week recap $title',
      'other': 'Yorin month recap $title',
    });
    return '$_temp0';
  }

  @override
  String habitsRecapThis(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'week': 'This week',
      'other': 'This month',
    });
    return '$_temp0';
  }

  @override
  String habitsRecapWeekRange(String first, String second) {
    return '$first – $second';
  }

  @override
  String get habitsRecaps => 'Recaps';

  @override
  String get habitsRemoveFromQueue => 'Remove from binge queue';

  @override
  String get habitsRename => 'Rename';

  @override
  String get habitsRenameList => 'Rename list';

  @override
  String get habitsResetMessage =>
      'You asked to reset a forgotten PIN. You can still unlock with the PIN until then.';

  @override
  String get habitsResume => 'Resume';

  @override
  String habitsRowTodayDone(int done, int target) {
    return '$done / $target today ✓';
  }

  @override
  String habitsRowTodayProgress(int done, int target) {
    return '$done / $target today';
  }

  @override
  String habitsScoreOutOf10(int score) {
    return '$score/10';
  }

  @override
  String get habitsSearchLibrary => 'Search library';

  @override
  String get habitsSeries => 'Series';

  @override
  String habitsSeriesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count series',
      one: '1 series',
    );
    return '$_temp0';
  }

  @override
  String get habitsSeriesNotFound => 'Series not found';

  @override
  String habitsSessionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sessions',
      one: '1 session',
    );
    return '$_temp0';
  }

  @override
  String get habitsSetAPin => 'Set a PIN';

  @override
  String get habitsSetChaptersInQueue =>
      'Set chapters a day in the Binge queue';

  @override
  String get habitsSetPin => 'Set PIN';

  @override
  String get habitsShareRecap => 'Share recap as image';

  @override
  String get habitsShareYearInReview => 'Share year in review as image';

  @override
  String get habitsShowProgressExample => '“Chapter 7 today · 4 left”';

  @override
  String get habitsShowProgressInReader => 'Show progress in the reader';

  @override
  String habitsSoFarVsLast(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'week': 'So far vs last week',
      'other': 'So far vs last month',
    });
    return '$_temp0';
  }

  @override
  String habitsSourceNumber(String id) {
    return 'Source $id';
  }

  @override
  String habitsSpokenBucket(String name, String chapters) {
    return '$name, $chapters';
  }

  @override
  String habitsSpokenDownOnLast(String kind, int percent) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'week': 'down $percent% on last week',
      'other': 'down $percent% on last month',
    });
    return '$_temp0';
  }

  @override
  String habitsSpokenGoalReached(int goal) {
    return 'Daily goal of $goal reached.';
  }

  @override
  String habitsSpokenGoalReachedStreak(int goal, int streak) {
    return 'Daily goal of $goal reached, $streak days in a row.';
  }

  @override
  String habitsSpokenMoreForGoal(int left, int goal) {
    return '$left more for your goal of $goal.';
  }

  @override
  String get habitsSpokenNoneToday =>
      'You haven\'t finished a chapter today yet.';

  @override
  String habitsSpokenReadToday(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
      one: '1 chapter',
    );
    return 'You\'ve read $_temp0 today.';
  }

  @override
  String habitsSpokenSameAsLast(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'week': 'same as last week',
      'other': 'same as last month',
    });
    return '$_temp0';
  }

  @override
  String habitsSpokenUpOnLast(String kind, int percent) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'week': 'up $percent% on last week',
      'other': 'up $percent% on last month',
    });
    return '$_temp0';
  }

  @override
  String habitsSpokenWeeks(String total, int thisWeek) {
    return '$total in total, $thisWeek this week';
  }

  @override
  String get habitsStartReset => 'Start 24-hour reset';

  @override
  String habitsStartedNewSeries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Started $count new series',
      one: 'Started 1 new series',
    );
    return '$_temp0';
  }

  @override
  String get habitsStatistics => 'Statistics';

  @override
  String get habitsStatusCancelled => 'Cancelled';

  @override
  String get habitsStatusCompleted => 'Completed';

  @override
  String get habitsStatusLicensed => 'Licensed';

  @override
  String get habitsStatusOnHiatus => 'On hiatus';

  @override
  String get habitsStatusOngoing => 'Ongoing';

  @override
  String get habitsStatusOther => 'Other';

  @override
  String get habitsStatusPublishingFinished => 'Publishing finished';

  @override
  String get habitsStatusUnknown => 'Unknown';

  @override
  String get habitsStep1Text =>
      'Pick a number, or give each series in your Binge queue its own chapters a day.';

  @override
  String get habitsStep1Title => 'Set a daily goal';

  @override
  String get habitsStep2Example => '12 days · best 30';

  @override
  String get habitsStep2Text =>
      'Every day you meet the goal adds one. Miss a day and it starts again.';

  @override
  String get habitsStep2Title => 'Keep a streak';

  @override
  String get habitsStep3Example => 'Forgot the PIN? It resets after 24 hours.';

  @override
  String get habitsStep3Text =>
      'Optional. After today’s goal, the next chapter you open asks for your PIN. It unlocks at midnight.';

  @override
  String get habitsStep3Title => 'Lock when you’re done';

  @override
  String get habitsStopWhenGoalMet => 'Stop reading when today\'s goal is met';

  @override
  String get habitsStreak => 'Streak';

  @override
  String habitsStreakBest(String streak, int best) {
    return '$streak (best $best)';
  }

  @override
  String get habitsStreakDetail =>
      'Counts the days in a row you met your goal. Comes with the goal.';

  @override
  String habitsSummaryRead(String time) {
    return '$time read';
  }

  @override
  String habitsThatsOfToday(int done, String title) {
    return 'That\'s $done of $title today';
  }

  @override
  String habitsThisSoFar(String kind, String summary) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'week': 'This week so far, $summary',
      'other': 'This month so far, $summary',
    });
    return '$_temp0';
  }

  @override
  String get habitsThreeTools => 'Three small tools. Use one, all, or none.';

  @override
  String habitsTimeOfDay(int hour, String minute, String period) {
    String _temp0 = intl.Intl.selectLogic(period, {'am': 'AM', 'other': 'PM'});
    return '$hour:$minute $_temp0';
  }

  @override
  String get habitsTimeOfDayTitle => 'Time of day';

  @override
  String get habitsTimeRead => 'Time read';

  @override
  String habitsToastChapterToday(int count) {
    return 'Chapter $count today';
  }

  @override
  String habitsToastGoalReached(String text) {
    return '$text · Goal reached 🔥';
  }

  @override
  String habitsToastLeftToGoal(String text, int left) {
    return '$text · $left left to goal';
  }

  @override
  String get habitsToday => 'Today';

  @override
  String habitsTodayCount(String count) {
    return 'Today $count';
  }

  @override
  String get habitsTodayLower => 'today';

  @override
  String get habitsTodaysPlan => 'Today\'s plan';

  @override
  String get habitsTopGenres => 'Top genres';

  @override
  String get habitsTopList => 'Top list';

  @override
  String get habitsTopLists => 'Top lists';

  @override
  String get habitsTopListsFooter =>
      'Rank your favourites. Add series from a list, or from a series\' page.';

  @override
  String get habitsTopSeries => 'Top series';

  @override
  String habitsTopSeriesRowLabel(int rank, String title, String chapters) {
    return 'Number $rank, $title, $chapters';
  }

  @override
  String get habitsTracked => 'Tracked';

  @override
  String habitsTrackerNumber(String id) {
    return 'Tracker $id';
  }

  @override
  String habitsTrendDown(int percent) {
    return 'Down $percent% on the month before';
  }

  @override
  String habitsTrendUp(int percent) {
    return 'Up $percent% on the month before';
  }

  @override
  String get habitsTurnOffLock => 'Turn off the lock';

  @override
  String get habitsUnderAMinute => 'Under a minute';

  @override
  String habitsUnitChapters(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'chapters',
      one: 'chapter',
    );
    return '$_temp0';
  }

  @override
  String habitsUnitDayStreak(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'days streak',
      one: 'day streak',
    );
    return '$_temp0';
  }

  @override
  String get habitsUnitRead => 'read';

  @override
  String habitsUnitSeries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'series',
    );
    return '$_temp0';
  }

  @override
  String get habitsUnlockWithPin => 'Unlock with PIN';

  @override
  String get habitsUnlockWithYourPin => 'Unlock with your PIN';

  @override
  String get habitsUnread => 'Unread';

  @override
  String habitsUnreadCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count unread',
      one: '1 unread',
    );
    return '$_temp0';
  }

  @override
  String habitsVsLast(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'week': 'Vs last week',
      'other': 'Vs last month',
    });
    return '$_temp0';
  }

  @override
  String get habitsWeekRecapEyebrow => 'WEEK RECAP';

  @override
  String get habitsWeekdayFriday => 'Friday';

  @override
  String get habitsWeekdayMonday => 'Monday';

  @override
  String get habitsWeekdaySaturday => 'Saturday';

  @override
  String get habitsWeekdayShortFriday => 'Fri';

  @override
  String get habitsWeekdayShortMonday => 'Mon';

  @override
  String get habitsWeekdayShortSaturday => 'Sat';

  @override
  String get habitsWeekdayShortSunday => 'Sun';

  @override
  String get habitsWeekdayShortThursday => 'Thu';

  @override
  String get habitsWeekdayShortTuesday => 'Tue';

  @override
  String get habitsWeekdayShortWednesday => 'Wed';

  @override
  String get habitsWeekdaySunday => 'Sunday';

  @override
  String get habitsWeekdayThursday => 'Thursday';

  @override
  String get habitsWeekdayTuesday => 'Tuesday';

  @override
  String get habitsWeekdayWednesday => 'Wednesday';

  @override
  String get habitsWeeks => 'Weeks';

  @override
  String get habitsWrongPin => 'That\'s not your PIN.';

  @override
  String get habitsYearInReview => 'Year in review';

  @override
  String habitsYearInReviewShareName(String year) {
    return 'Yorin $year in review';
  }

  @override
  String habitsYearInReviewTitle(String year) {
    return '$year in review';
  }

  @override
  String get habitsYesterday => 'Yesterday';

  @override
  String habitsYourNote(String note) {
    return 'Your note: $note';
  }

  @override
  String habitsYourReadingDays(String weekday) {
    String _temp0 = intl.Intl.selectLogic(weekday, {
      'Monday': 'Mondays are your reading days',
      'Tuesday': 'Tuesdays are your reading days',
      'Wednesday': 'Wednesdays are your reading days',
      'Thursday': 'Thursdays are your reading days',
      'Friday': 'Fridays are your reading days',
      'Saturday': 'Saturdays are your reading days',
      'other': 'Sundays are your reading days',
    });
    return '$_temp0';
  }

  @override
  String habitsYourScore(int score) {
    return 'Your score: $score/10';
  }

  @override
  String get habitsYourScoreNotRated => 'Your score, not rated';

  @override
  String habitsYourScoreOutOf(int score) {
    return 'Your score, $score out of 10';
  }

  @override
  String get libraryAddCategory => 'Add category';

  @override
  String get libraryAddToQueue => 'Add to queue';

  @override
  String get libraryBingeQueue => 'Binge queue';

  @override
  String get libraryCancelUpdate => 'Cancel update';

  @override
  String get libraryCategoriesHeader => 'Library categories';

  @override
  String get libraryCategoriesHint =>
      'Swipe to rename or delete. Hold and drag to reorder.';

  @override
  String get libraryCategoryCollapseHint => 'Collapses the category';

  @override
  String get libraryCategoryEmpty => 'Nothing in this category';

  @override
  String get libraryCategoryExpandHint => 'Expands the category';

  @override
  String get libraryCategoryHeader => 'Category header';

  @override
  String get libraryCategoryHeaderScroll => 'Scroll away';

  @override
  String get libraryCategoryHeaderStick => 'Stick';

  @override
  String get libraryCategoryLayout => 'Category layout';

  @override
  String get libraryCategoryLayoutSections => 'Sections';

  @override
  String get libraryCategoryLayoutTabs => 'Tabs';

  @override
  String get libraryCategoryLayoutTitleOnly => 'Title only';

  @override
  String get libraryCategoryNameTaken => 'That name is taken';

  @override
  String get libraryCategoryNameTakenMessage =>
      'Another category already has this name.';

  @override
  String libraryCategorySeries(int count) {
    return '$count series';
  }

  @override
  String libraryCategorySeriesCollapsed(int count) {
    return '$count series, collapsed';
  }

  @override
  String libraryCategorySeriesExpanded(int count) {
    return '$count series, expanded';
  }

  @override
  String libraryChaptersLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters left',
      one: '1 chapter left',
    );
    return '$_temp0';
  }

  @override
  String libraryChaptersRead(int read, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$read of $total chapters read',
      one: '$read of 1 chapter read',
    );
    return '$_temp0';
  }

  @override
  String get libraryClear => 'Clear';

  @override
  String get libraryClearFilters => 'Clear filters';

  @override
  String get libraryConfidenceLikely => 'Likely';

  @override
  String get libraryConfidenceMaybe => 'Maybe';

  @override
  String get libraryConfidenceVeryLikely => 'Very likely';

  @override
  String get libraryContinueButton => 'Continue reading button';

  @override
  String get libraryContinueReading => 'Continue reading';

  @override
  String get libraryDefaultCategory => 'Default';

  @override
  String get libraryDeselectAll => 'Deselect all';

  @override
  String get libraryDownloadBadge => 'Download badge';

  @override
  String get libraryDownloadBookmarked => 'Bookmarked';

  @override
  String get libraryDownloads => 'Downloads';

  @override
  String get libraryEditBingeQueue => 'Edit binge queue';

  @override
  String get libraryEditSmartCategory => 'Edit smart category';

  @override
  String get libraryEmptyMessage =>
      'Add manga from Browse and they will show up here, sorted into your categories.';

  @override
  String get libraryEmptyTitle => 'Your library is empty';

  @override
  String get libraryFilterBookmarked => 'Bookmarked';

  @override
  String get libraryFilterCompleted => 'Completed';

  @override
  String get libraryFilterDownloaded => 'Downloaded';

  @override
  String get libraryFilterInProgress => 'In progress';

  @override
  String get libraryFilterNotBookmarked => 'Not bookmarked';

  @override
  String get libraryFilterNotDownloaded => 'Not downloaded';

  @override
  String get libraryFilterNotStarted => 'Not started';

  @override
  String get libraryFilterNotTracked => 'Not tracked';

  @override
  String get libraryFilterOngoing => 'Ongoing';

  @override
  String get libraryFilterRead => 'Read';

  @override
  String get libraryFilterSeriesType => 'Series type';

  @override
  String get libraryFilterTracked => 'Tracked';

  @override
  String get libraryFilterUnread => 'Unread';

  @override
  String libraryFiltersActive(int count) {
    return '$count active';
  }

  @override
  String get libraryGridSize => 'Grid size';

  @override
  String get libraryHideFilters => 'Hide filters';

  @override
  String get libraryHideSidebar => 'Hide sidebar';

  @override
  String get libraryLanguageBadge => 'Language badge';

  @override
  String get libraryLayout => 'Layout';

  @override
  String get libraryLayoutComfortableGrid => 'Comfortable grid';

  @override
  String get libraryLayoutCompactGrid => 'Compact grid';

  @override
  String get libraryLayoutCoverOnlyGrid => 'Cover only grid';

  @override
  String get libraryLayoutList => 'List';

  @override
  String get libraryLocal => 'Local';

  @override
  String get libraryManageModes => 'Manage modes…';

  @override
  String libraryMarkChapterRead(String chapter) {
    return 'Mark $chapter as read';
  }

  @override
  String libraryMarkNewChaptersRead(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Mark $count new chapters as read',
      one: 'Mark 1 new chapter as read',
    );
    return '$_temp0';
  }

  @override
  String get libraryMarkRead => 'Mark read';

  @override
  String get libraryMarkUnread => 'Mark unread';

  @override
  String get libraryModeAnime => 'Anime';

  @override
  String get libraryModeChipHint =>
      'Switches between the sections that are turned on';

  @override
  String libraryModeChipLabel(String mode) {
    return 'Mode, $mode';
  }

  @override
  String libraryModeCount(int count) {
    return '$count in library';
  }

  @override
  String get libraryModeManga => 'Manga';

  @override
  String get libraryModeMoviesTV => 'Movies & TV';

  @override
  String get libraryModeNovels => 'Books';

  @override
  String get libraryModeOn => 'On';

  @override
  String get libraryModeRailHint => 'Switch mode';

  @override
  String libraryModeRailLabel(String mode) {
    return 'Mode: $mode';
  }

  @override
  String get libraryModeRailTV => 'TV';

  @override
  String libraryModeUnavailableMessage(String mode) {
    return 'Your $mode library shows here once that part of the app is set up.';
  }

  @override
  String libraryModeUnavailableTitle(String mode) {
    return '$mode library';
  }

  @override
  String get libraryModesFooter =>
      'Off hides a mode everywhere: the mode switch, Library, Recents, Browse and Search. What you added stays, and comes back when you turn it on. One mode always stays on.';

  @override
  String get libraryModesTitle => 'Modes';

  @override
  String libraryMonthShort(String month) {
    String _temp0 = intl.Intl.selectLogic(month, {
      'jan': 'Jan',
      'feb': 'Feb',
      'mar': 'Mar',
      'apr': 'Apr',
      'may': 'May',
      'jun': 'Jun',
      'jul': 'Jul',
      'aug': 'Aug',
      'sep': 'Sep',
      'oct': 'Oct',
      'nov': 'Nov',
      'dec': 'Dec',
      'other': '$month',
    });
    return '$_temp0';
  }

  @override
  String get libraryMove => 'Move';

  @override
  String get libraryNewSmartCategory => 'New smart category';

  @override
  String get libraryNextCategory => 'Next category';

  @override
  String get libraryNoCategories => 'No categories yet';

  @override
  String get libraryNoMatches => 'No matches';

  @override
  String get libraryNoMatchesMessage =>
      'No manga in your library match the filters.';

  @override
  String libraryNoResults(String query) {
    return 'No results for \"$query\"';
  }

  @override
  String get libraryNoResultsMessage =>
      'Check the spelling or try a new search. Or let the library pick something for you.';

  @override
  String get libraryNoSeriesSelected => 'No series selected';

  @override
  String get libraryNoSeriesSelectedHint =>
      'Pick a series in your library to see it here.';

  @override
  String get libraryOpenSeries => 'Open series';

  @override
  String get libraryOptionsButton => 'Filter, sort and display';

  @override
  String get libraryOptionsTabCategories => 'Categories';

  @override
  String get libraryOptionsTabDisplay => 'Display';

  @override
  String get libraryOptionsTabFilter => 'Filter';

  @override
  String get libraryOptionsTabSort => 'Sort';

  @override
  String get libraryPinToTop => 'Pin to top';

  @override
  String get libraryPinned => 'Pinned';

  @override
  String get libraryPreviousCategory => 'Previous category';

  @override
  String get libraryRemoveFromQueue => 'Remove from queue';

  @override
  String get libraryRename => 'Rename';

  @override
  String get libraryRenameCategory => 'Rename category';

  @override
  String get libraryRhythmDaily => 'Usually updates daily';

  @override
  String libraryRhythmEveryNDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Usually updates every $days days',
      one: 'Usually updates daily',
    );
    return '$_temp0';
  }

  @override
  String get libraryRhythmFortnightly => 'Usually updates every 2 weeks';

  @override
  String libraryRhythmHiatus(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Likely on hiatus: no new chapter in $days days',
      one: 'Likely on hiatus: no new chapter in 1 day',
    );
    return '$_temp0';
  }

  @override
  String get libraryRhythmIrregular => 'Updates irregularly';

  @override
  String libraryRhythmIrregularAbout(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Updates irregularly, about every $days days',
      one: 'Updates irregularly, about every day',
    );
    return '$_temp0';
  }

  @override
  String get libraryRhythmMonthly => 'Usually updates monthly';

  @override
  String libraryRhythmWeekly(String weekday) {
    String _temp0 = intl.Intl.selectLogic(weekday, {
      'sunday': 'Usually updates on Sundays',
      'monday': 'Usually updates on Mondays',
      'tuesday': 'Usually updates on Tuesdays',
      'wednesday': 'Usually updates on Wednesdays',
      'thursday': 'Usually updates on Thursdays',
      'friday': 'Usually updates on Fridays',
      'saturday': 'Usually updates on Saturdays',
      'other': 'Usually updates weekly',
    });
    return '$_temp0';
  }

  @override
  String get librarySearchPlaceholder => 'Search library';

  @override
  String get librarySections => 'Library sections';

  @override
  String get librarySelectAll => 'Select all';

  @override
  String get librarySelectInverse => 'Select inverse';

  @override
  String get librarySeriesTypeComic => 'Comic';

  @override
  String get librarySeriesTypeManga => 'Manga';

  @override
  String get librarySeriesTypeManhua => 'Manhua';

  @override
  String get librarySeriesTypeManhwa => 'Manhwa';

  @override
  String get librarySeriesTypeWebtoon => 'Webtoon';

  @override
  String libraryShelfAddedDaysAgo(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Added $days days ago',
      one: 'Added 1 day ago',
    );
    return '$_temp0';
  }

  @override
  String libraryShelfAllRead(int count) {
    return 'All $count read';
  }

  @override
  String libraryShelfReadDaysAgo(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Read $days days ago',
      one: 'Read 1 day ago',
    );
    return '$_temp0';
  }

  @override
  String get libraryShowFilters => 'Show filters';

  @override
  String get libraryShowItemCounts => 'Show number of items';

  @override
  String get libraryShowSidebar => 'Show sidebar';

  @override
  String get librarySidebarGoToHeader => 'Go to';

  @override
  String get librarySidebarModeHeader => 'Mode';

  @override
  String get librarySmartCategories => 'Smart categories';

  @override
  String librarySortAscending(String sort) {
    return '$sort, ascending';
  }

  @override
  String get librarySortByTitle => 'Title';

  @override
  String librarySortCategory(String category) {
    return 'Sort $category';
  }

  @override
  String get librarySortDateAdded => 'Date added';

  @override
  String get librarySortDateFetched => 'Date fetched';

  @override
  String librarySortDescending(String sort) {
    return '$sort, descending';
  }

  @override
  String get librarySortDragAndDrop => 'Drag & drop';

  @override
  String get librarySortFooter =>
      'Sorts every category. Each category header can also pick its own sort.';

  @override
  String get librarySortLastRead => 'Last read';

  @override
  String get librarySortLatestChapter => 'Latest chapter';

  @override
  String get librarySortPersonalScore => 'Your score';

  @override
  String get librarySortTotalChapters => 'Total chapters';

  @override
  String get librarySortUnread => 'Unread';

  @override
  String get librarySpokenLocal => 'local';

  @override
  String get libraryStalled => 'Stalled';

  @override
  String get libraryStatusBadge => 'Tracker status badge';

  @override
  String librarySummaryCaughtUp(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count series · all caught up',
      one: '1 series · all caught up',
    );
    return '$_temp0';
  }

  @override
  String librarySummaryUnread(int count, int unread) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count series · $unread unread',
      one: '1 series · $unread unread',
    );
    return '$_temp0';
  }

  @override
  String get librarySurpriseAnother => 'Another one';

  @override
  String librarySurpriseChaptersWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters waiting',
      one: '1 chapter waiting',
    );
    return '$_temp0';
  }

  @override
  String get librarySurpriseEmptyMessage =>
      'Series you plan to read, haven\'t started or left for a while show up here.';

  @override
  String get librarySurpriseEmptyTitle => 'Nothing to pick from';

  @override
  String get librarySurpriseMe => 'Surprise me';

  @override
  String librarySurpriseNotReadDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'You haven\'t read it in $days days',
      one: 'You haven\'t read it in 1 day',
    );
    return '$_temp0';
  }

  @override
  String get librarySurpriseNotStarted => 'In your library, never started';

  @override
  String librarySurpriseOpen(String title) {
    return 'Open $title';
  }

  @override
  String get librarySurprisePlanToRead => 'On your plan-to-read list';

  @override
  String get librarySurpriseRead => 'Read';

  @override
  String librarySurpriseStoppedMonths(int months) {
    String _temp0 = intl.Intl.pluralLogic(
      months,
      locale: localeName,
      other: 'You stopped reading $months months ago',
      one: 'You stopped reading 1 month ago',
    );
    return '$_temp0';
  }

  @override
  String get libraryTitle => 'Library';

  @override
  String get libraryTopLists => 'Top lists';

  @override
  String get libraryTrackLibrary => 'Track your library';

  @override
  String get libraryTrackStatusCompleted => 'Completed';

  @override
  String get libraryTrackStatusDropped => 'Dropped';

  @override
  String get libraryTrackStatusOnHold => 'On hold';

  @override
  String get libraryTrackStatusPlanToRead => 'Plan to read';

  @override
  String get libraryTrackStatusReading => 'Reading';

  @override
  String get libraryUnpin => 'Unpin';

  @override
  String get libraryUnreadBadge => 'Unread badge';

  @override
  String get libraryUnreadBadgeCount => 'Unread count';

  @override
  String get libraryUnreadBadgeDot => 'Unread dot';

  @override
  String get libraryUnreadBadgeHide => 'Hide';

  @override
  String get libraryUpNext => 'Up next';

  @override
  String libraryUpNextValue(int count, String chapter) {
    return '$count new, next $chapter';
  }

  @override
  String get libraryUpcoming => 'Upcoming';

  @override
  String libraryUpcomingDay(String weekday, String month, int day) {
    return '$weekday, $month $day';
  }

  @override
  String get libraryUpcomingFooter =>
      'Guessed from when each series\' chapters came out. Finished series, ones on hiatus and ones with only a few chapters aren\'t shown.';

  @override
  String get libraryUpcomingNothing => 'Nothing expected';

  @override
  String get libraryUpcomingToday => 'Today';

  @override
  String get libraryUpcomingTomorrow => 'Tomorrow';

  @override
  String get libraryUpdate => 'Update';

  @override
  String get libraryUpdateCategory => 'Update category';

  @override
  String get libraryUpdateLibrary => 'Update library';

  @override
  String get libraryUpdateMenu => 'Library update';

  @override
  String libraryUpdateProgress(int done, int total) {
    return '$done of $total';
  }

  @override
  String get libraryUpdating => 'Updating library';

  @override
  String libraryWeekday(String weekday) {
    String _temp0 = intl.Intl.selectLogic(weekday, {
      'sunday': 'Sunday',
      'monday': 'Monday',
      'tuesday': 'Tuesday',
      'wednesday': 'Wednesday',
      'thursday': 'Thursday',
      'friday': 'Friday',
      'saturday': 'Saturday',
      'other': '$weekday',
    });
    return '$_temp0';
  }

  @override
  String get libraryWhatGetsUpdated => 'What gets updated';

  @override
  String get mediaAdaptsToConnection => 'Adapts to your connection';

  @override
  String get mediaAddARepository => 'Add a repository';

  @override
  String get mediaAddAddon => 'Add add-on';

  @override
  String get mediaAddHeader => 'Add';

  @override
  String mediaAddRepositories(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Add $count repositories',
      one: 'Add',
    );
    return '$_temp0';
  }

  @override
  String get mediaAddRepository => 'Add repository';

  @override
  String get mediaAddServer => 'Add server';

  @override
  String get mediaAddToLibrary => 'Add to library';

  @override
  String get mediaAddToPlanToWatch => 'Add to Plan to watch';

  @override
  String get mediaAddTracking => 'Add tracking';

  @override
  String mediaAddedSources(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Added $name: $count sources.',
      one: 'Added $name: 1 source.',
    );
    return '$_temp0';
  }

  @override
  String mediaAddonCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count add-ons',
      one: '1 add-on',
    );
    return '$_temp0';
  }

  @override
  String get mediaAddonFallback => 'Add-on';

  @override
  String get mediaAddonsPlugins => 'Add-ons & plugins';

  @override
  String get mediaAddonsPluginsCaption =>
      'Stremio add-ons and plugins for this title';

  @override
  String get mediaAddonsPurpose =>
      'Streams for movies, shows and anime from Stremio add-ons';

  @override
  String get mediaAddonsTorrents => 'Add-ons & torrents';

  @override
  String get mediaAddonsTorrentsDetail => 'Used only if sources fail';

  @override
  String get mediaAfter => 'After';

  @override
  String get mediaAfternoon => 'Afternoon';

  @override
  String mediaAirDate(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.yMMMd(localeName);
    final String dateString = dateDateFormat.format(date);

    return '$dateString';
  }

  @override
  String get mediaAirDates => 'Air dates';

  @override
  String get mediaAirPlay => 'AirPlay';

  @override
  String get mediaAllEpisodes => 'All episodes';

  @override
  String get mediaAllSources => 'All sources';

  @override
  String get mediaAlsoKnownAs => 'Also known as';

  @override
  String mediaAlsoRemoveFrom(String tracker) {
    return 'Also remove from $tracker';
  }

  @override
  String get mediaAlways => 'Always';

  @override
  String get mediaAlwaysStartOver => 'Always start over';

  @override
  String get mediaAniListBusy => 'AniList is busy. Try again in a minute.';

  @override
  String mediaAniListHttpError(int status) {
    return 'AniList answered with HTTP $status.';
  }

  @override
  String get mediaAnimeNoTmdbId => 'This anime has no TMDB id on ani.zip';

  @override
  String get mediaAnimeSources => 'Anime sources';

  @override
  String get mediaAniyomiRepo =>
      'This is an Aniyomi anime extension repository. Yorin can\'t run Aniyomi extensions. For anime, add Stremio add-ons or plugins in Sources.';

  @override
  String get mediaAnotherStream => 'another stream';

  @override
  String get mediaApiKey => 'API key';

  @override
  String mediaAppNotInstalled(String app) {
    return '$app isn\'t installed';
  }

  @override
  String get mediaAppearance => 'Appearance';

  @override
  String get mediaApproveOnSimkl => 'Approve this code on Simkl';

  @override
  String get mediaAscending => 'ascending';

  @override
  String get mediaAsk => 'Ask';

  @override
  String get mediaAtTheEndOf => 'At the end of';

  @override
  String get mediaAudio => 'Audio';

  @override
  String get mediaAudioAndSubs => 'Audio & Subs';

  @override
  String get mediaAudioAndSubtitles => 'Audio & Subtitles';

  @override
  String get mediaAudioAndSubtitlesLower => 'Audio and subtitles';

  @override
  String get mediaAudioOriginal => 'Original';

  @override
  String get mediaAutoQuality => 'Auto';

  @override
  String get mediaAutoplayNext => 'Autoplay next episode';

  @override
  String get mediaBackground => 'Background';

  @override
  String mediaBadgeContinue(String season, int episode) {
    return 'Continue $season · E$episode';
  }

  @override
  String get mediaBadgeHide => 'Hide';

  @override
  String get mediaBadgeNewCount => 'New count';

  @override
  String get mediaBadgeNewDot => 'New dot';

  @override
  String mediaBadgeStart(String season) {
    return 'Start $season';
  }

  @override
  String mediaBadgeWatched(String season) {
    return '$season · Watched';
  }

  @override
  String mediaBecauseYouWatched(String title) {
    return 'Because you watched $title';
  }

  @override
  String get mediaBeforeYouPlayTorrent => 'Before you play a torrent';

  @override
  String get mediaBestMatch => 'Best match';

  @override
  String mediaBestMatchFrom(String addon) {
    return 'Best match · $addon';
  }

  @override
  String mediaBestMatchProvider(String provider) {
    return 'Best match · $provider';
  }

  @override
  String get mediaBrowseSources => 'Browse sources';

  @override
  String mediaBufferingOf(int percent, String size, int peers) {
    String _temp0 = intl.Intl.pluralLogic(
      peers,
      locale: localeName,
      other: '$peers peers',
      one: '1 peer',
    );
    return 'Buffering $percent% of $size · $_temp0';
  }

  @override
  String get mediaBulkAll => 'All';

  @override
  String get mediaBulkAllUnwatched => 'All unwatched';

  @override
  String get mediaBulkNext10 => 'Next 10';

  @override
  String get mediaBulkNext5 => 'Next 5';

  @override
  String get mediaCacheSize => 'Cache size';

  @override
  String get mediaCancelDownload => 'Cancel download';

  @override
  String get mediaCantPlay => 'Can\'t play';

  @override
  String get mediaCantPlayEpisode => 'Can\'t play this episode';

  @override
  String mediaCatchUpAsk(String tracker, int progress, String range) {
    return '$tracker says you\'re at E$progress. Mark $range watched?';
  }

  @override
  String get mediaCategories => 'Categories';

  @override
  String get mediaCategoryBoth => 'Both';

  @override
  String get mediaCategoryHeader => 'Category header';

  @override
  String get mediaCategoryLayout => 'Category layout';

  @override
  String get mediaCategoryName => 'Name';

  @override
  String get mediaCategoryShowIn => 'Show in';

  @override
  String mediaCategoryTitleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count titles',
      one: '1 titles',
    );
    return '$_temp0';
  }

  @override
  String mediaCategoryTitleCountState(int count, String state) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count titles, $state',
      one: '1 titles, $state',
    );
    return '$_temp0';
  }

  @override
  String get mediaCellularOff =>
      'Streaming on cellular is off. Change it in Settings → Watching.';

  @override
  String mediaCellularUsesData(String episode) {
    return 'Streaming $episode uses mobile data. Change this in Settings → Watching.';
  }

  @override
  String get mediaChange => 'Change';

  @override
  String get mediaChangeDownloadSource => 'Change download source…';

  @override
  String get mediaCheckNeeded => 'Check needed';

  @override
  String get mediaChecked => 'Checked';

  @override
  String get mediaChecking => 'Checking…';

  @override
  String mediaCheckingSource(String source) {
    return 'Checking $source…';
  }

  @override
  String get mediaChooseAnotherSource => 'Choose another source';

  @override
  String get mediaChooseManually => 'Choose manually';

  @override
  String get mediaChooseSource => 'Choose source';

  @override
  String get mediaChooseSourceEllipsis => 'Choose source…';

  @override
  String get mediaClear => 'Clear';

  @override
  String get mediaClearFilters => 'Clear filters';

  @override
  String get mediaClearSearch => 'Clear search';

  @override
  String get mediaClearTorrentCache => 'Clear torrent cache';

  @override
  String get mediaCloseSearch => 'Close search';

  @override
  String get mediaCloudStreamRepo =>
      'This is a CloudStream repository. CloudStream extensions are Android code made for the CloudStream app, and Yorin can\'t run them. Yorin runs Nuvio and SkyStream plugins.';

  @override
  String mediaCloudflareCheck(String host) {
    return '$host is showing a Cloudflare or captcha check.';
  }

  @override
  String get mediaCode => 'Code';

  @override
  String get mediaCollapsed => 'collapsed';

  @override
  String get mediaCollapsesCategory => 'Collapses the category';

  @override
  String get mediaColorCyan => 'Cyan';

  @override
  String get mediaColorGray => 'Gray';

  @override
  String get mediaColorGreen => 'Green';

  @override
  String get mediaColorPink => 'Pink';

  @override
  String get mediaColorWhite => 'White';

  @override
  String get mediaColorYellow => 'Yellow';

  @override
  String get mediaConnect => 'Connect';

  @override
  String get mediaConnected => 'Connected';

  @override
  String get mediaConnectionFailed => 'The connection failed.';

  @override
  String mediaContinueAt(String time, String device) {
    return 'Continue at $time · $device';
  }

  @override
  String get mediaContinueWatching => 'Continue watching';

  @override
  String get mediaContinueWatchingFooter =>
      'Titles you have started and not finished, most recently watched first.';

  @override
  String mediaContinueWith(String source) {
    return 'Continue with $source';
  }

  @override
  String get mediaContinueWithDetail =>
      'The source you last watched this title on';

  @override
  String get mediaCouldNotCheck => 'Couldn\'t check';

  @override
  String mediaCouldNotCreateCategory(String name) {
    return 'Couldn\'t create the $name category.';
  }

  @override
  String mediaCouldNotFindOn(String title, String source) {
    return 'Couldn\'t find $title on $source';
  }

  @override
  String get mediaCouldNotLoad => 'Couldn\'t load';

  @override
  String mediaCouldNotLoadRow(String title) {
    return 'Couldn\'t load $title';
  }

  @override
  String mediaCouldNotLoadStreams(String error) {
    return 'Couldn\'t load streams. $error';
  }

  @override
  String mediaCouldNotLoadSubtitles(String name) {
    return 'Could not load $name subtitles';
  }

  @override
  String mediaCouldNotOpen(String name) {
    return 'Couldn\'t open $name';
  }

  @override
  String get mediaCouldNotOpenBrowserTrakt =>
      'Couldn\'t open the browser for Trakt.';

  @override
  String mediaCouldNotSave(String title) {
    return 'Couldn\'t save $title.';
  }

  @override
  String get mediaCouldNotSearch => 'Couldn\'t search';

  @override
  String get mediaCouldNotStartTorrent => 'Couldn\'t start the torrent';

  @override
  String mediaCouldNotSwitchTo(String choice) {
    return 'Could not switch to $choice';
  }

  @override
  String mediaCouldNotUpdate(String trackers) {
    return 'Couldn\'t update $trackers';
  }

  @override
  String mediaCouldNotUpdateLogIn(String trackers, String tracker) {
    return 'Couldn\'t update $trackers: log in to $tracker again';
  }

  @override
  String mediaCouldNotUpdateOffline(String trackers) {
    return 'Couldn\'t update $trackers · will retry when back online';
  }

  @override
  String mediaCouldNotUpdateReason(String trackers, String reason) {
    return 'Couldn\'t update $trackers. $reason';
  }

  @override
  String get mediaCountdownAiringNow => 'airing now';

  @override
  String mediaCountdownEpisode(int episode, String countdown) {
    return 'E$episode $countdown';
  }

  @override
  String mediaCountdownInDays(int days) {
    return 'in ${days}d';
  }

  @override
  String mediaCountdownInDaysHours(int days, int hours) {
    return 'in ${days}d ${hours}h';
  }

  @override
  String mediaCountdownInHours(int hours) {
    return 'in ${hours}h';
  }

  @override
  String mediaCountdownInHoursMinutes(int hours, int minutes) {
    return 'in ${hours}h ${minutes}m';
  }

  @override
  String mediaCountdownInMinutes(int minutes) {
    return 'in ${minutes}m';
  }

  @override
  String get mediaCreate => 'Create';

  @override
  String get mediaCurrentSource => 'Current source';

  @override
  String get mediaCustom => 'Custom';

  @override
  String get mediaCustomizePage => 'Customize page…';

  @override
  String mediaDeadEndLast(String message) {
    return 'Last error: $message';
  }

  @override
  String mediaDeadEndTried(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Tried $count streams.',
      one: 'Tried 1 stream.',
    );
    return '$_temp0';
  }

  @override
  String get mediaDecrement => 'Decrement';

  @override
  String get mediaDefaultSettings => 'Default settings';

  @override
  String get mediaDeleteDownload => 'Delete download';

  @override
  String mediaDeleteName(String name) {
    return 'Delete $name';
  }

  @override
  String get mediaDescending => 'descending';

  @override
  String get mediaDetailAired => 'Aired';

  @override
  String get mediaDetailAverageScore => 'Average score';

  @override
  String get mediaDetailAwards => 'Awards';

  @override
  String get mediaDetailCertification => 'Certification';

  @override
  String get mediaDetailCountry => 'Country';

  @override
  String get mediaDetailDirector => 'Director';

  @override
  String get mediaDetailEpisodeLength => 'Episode length';

  @override
  String get mediaDetailEpisodes => 'Episodes';

  @override
  String mediaDetailFailed(String detail) {
    return '$detail · failed';
  }

  @override
  String get mediaDetailFormat => 'Format';

  @override
  String get mediaDetailImdbRating => 'IMDb rating';

  @override
  String get mediaDetailMeanScore => 'Mean score';

  @override
  String get mediaDetailNativeTitle => 'Native title';

  @override
  String mediaDetailNeedsHeaders(String detail) {
    return '$detail · needs headers';
  }

  @override
  String get mediaDetailNetwork => 'Network';

  @override
  String mediaDetailOpenElsewhere(String detail) {
    return '$detail · open in another app';
  }

  @override
  String get mediaDetailReleased => 'Released';

  @override
  String get mediaDetailRuntime => 'Runtime';

  @override
  String get mediaDetailSeason => 'Season';

  @override
  String get mediaDetailSource => 'Source';

  @override
  String get mediaDetailStatus => 'Status';

  @override
  String get mediaDetailStudios => 'Studios';

  @override
  String get mediaDetailTmdbRating => 'TMDB rating';

  @override
  String get mediaDetailWatchingOn => 'Watching on';

  @override
  String get mediaDetailWriters => 'Writers';

  @override
  String get mediaDismiss => 'Dismiss';

  @override
  String get mediaDismissesTip => 'Dismisses the tip';

  @override
  String get mediaDisplay => 'Display';

  @override
  String get mediaDisplayOptions => 'Display options';

  @override
  String mediaDockWatchingFrom(String kind) {
    return 'Watching from · $kind';
  }

  @override
  String get mediaDownload => 'Download';

  @override
  String get mediaDownloadBadge => 'Download badge';

  @override
  String get mediaDownloadChooseWhere => 'Choose where to download from';

  @override
  String mediaDownloadDownloadedSize(String size) {
    return 'Downloaded · $size';
  }

  @override
  String mediaDownloadDownloadingPercent(int percent) {
    return 'Downloading · $percent%';
  }

  @override
  String get mediaDownloadEllipsis => 'Download…';

  @override
  String mediaDownloadEpisodeFrom(String episode) {
    return 'Download $episode from…';
  }

  @override
  String get mediaDownloadFailed => 'Download failed';

  @override
  String mediaDownloadFrom(String source) {
    return 'From $source';
  }

  @override
  String get mediaDownloadFromEllipsis => 'Download from…';

  @override
  String get mediaDownloadOptions => 'Download options';

  @override
  String get mediaDownloadPaused => 'Paused';

  @override
  String get mediaDownloadPreparing => 'Preparing';

  @override
  String mediaDownloadProgressOf(String percent, String done, String total) {
    return '$percent · $done of $total';
  }

  @override
  String get mediaDownloadQueued => 'Queued';

  @override
  String get mediaDownloadSelected => 'Download selected';

  @override
  String mediaDownloadTapToResume(String percent) {
    return '$percent · tap to resume';
  }

  @override
  String get mediaDownloadWaitingConnection => 'Waiting for a connection';

  @override
  String get mediaDownloadWaitingWifi => 'Waiting for Wi-Fi';

  @override
  String get mediaDownloaded => 'Downloaded';

  @override
  String get mediaDownloading => 'Downloading';

  @override
  String mediaDownloadingEpisodes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Downloading $count episodes',
      one: 'Downloading 1 episode',
    );
    return '$_temp0';
  }

  @override
  String get mediaDub => 'Dub';

  @override
  String mediaDurationHours(int hours) {
    return '${hours}h';
  }

  @override
  String mediaDurationHoursMinutes(int hours, String minutes) {
    return '${hours}h ${minutes}m';
  }

  @override
  String mediaDurationMinutes(int minutes) {
    return '${minutes}m';
  }

  @override
  String mediaDurationSeconds(int seconds) {
    return '${seconds}s';
  }

  @override
  String get mediaEarlier => 'Earlier';

  @override
  String get mediaEdge => 'Edge';

  @override
  String get mediaEdgeNone => 'None';

  @override
  String get mediaEdgeOutline => 'Outline';

  @override
  String get mediaEdgeShadow => 'Shadow';

  @override
  String get mediaEdgeSoft => 'Soft';

  @override
  String get mediaEditCategories => 'Edit categories';

  @override
  String get mediaEditDiscover => 'Edit Discover';

  @override
  String get mediaEditDiscoverFooter =>
      'Drag to reorder. Hidden rows stay off until you switch them back on.';

  @override
  String get mediaEmbedded => 'Embedded';

  @override
  String get mediaEmptyAnimeMessage =>
      'Find a series in Browse and add it to your library. It shows up here with your progress.';

  @override
  String get mediaEmptyCategoryMessage =>
      'Long-press a title to move it to this category.';

  @override
  String get mediaEmptyMoviesMessage =>
      'Find movies and shows in Browse › Discover. Titles you add show up here.';

  @override
  String get mediaEndOfEpisode => 'End of episode';

  @override
  String get mediaEngineAutomatic => 'Automatic';

  @override
  String get mediaEngineAvPlayer => 'Always AVPlayer';

  @override
  String get mediaEngineFooterAutomatic =>
      'Automatic plays HLS and MP4 with AVPlayer, and MKV, WebM and styled (ASS) subtitles with mpv. A stream AVPlayer can\'t open gets another try with mpv.';

  @override
  String get mediaEngineFooterAvPlayer =>
      'MKV streams are skipped, and styled subtitles show as plain text.';

  @override
  String get mediaEngineFooterMpv =>
      'Everything plays with mpv. Picture in Picture and AirPlay video need AVPlayer.';

  @override
  String get mediaEngineMpv => 'Always mpv';

  @override
  String mediaEntryHasNoEpisode(String title, String episode) {
    return '$title has no $episode here.';
  }

  @override
  String mediaEpisodeCode(String code) {
    return 'Episode $code';
  }

  @override
  String mediaEpisodeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count episodes',
      one: '1 episode',
    );
    return '$_temp0';
  }

  @override
  String mediaEpisodeIsOut(int episode) {
    return 'Episode $episode is out';
  }

  @override
  String mediaEpisodeNumber(String number) {
    return 'Episode $number';
  }

  @override
  String get mediaEpisodeRatings => 'Episode ratings';

  @override
  String get mediaEpisodeSearchPlaceholder => 'Episode number or title';

  @override
  String get mediaEpisodes => 'Episodes';

  @override
  String mediaEpisodesCount(int count) {
    return '$count episodes';
  }

  @override
  String mediaEpisodesLeft(int count) {
    return '$count episodes';
  }

  @override
  String mediaEpisodesProgress(int progress) {
    return 'Episodes $progress';
  }

  @override
  String mediaEpisodesProgressTotal(int progress, int total) {
    return 'Episodes $progress / $total';
  }

  @override
  String mediaEpisodesWatchedOf(int seen, int total) {
    return '$seen of $total episodes watched';
  }

  @override
  String get mediaErrorDecoder => 'This device can\'t decode this stream';

  @override
  String get mediaErrorFormat => 'This stream\'s format isn\'t supported';

  @override
  String get mediaErrorNetwork => 'Couldn\'t reach the stream';

  @override
  String get mediaErrorNotVideo =>
      'The server sent a web page instead of a video';

  @override
  String get mediaErrorRefused => 'The server refused this stream';

  @override
  String get mediaEvening => 'Evening';

  @override
  String get mediaEveryLanguage => 'Every language';

  @override
  String get mediaExitFullScreen => 'Exit full screen';

  @override
  String get mediaExpanded => 'expanded';

  @override
  String get mediaExpandsCategory => 'Expands the category';

  @override
  String mediaExtensionLacksEpisode(String name) {
    return '$name doesn\'t have this episode';
  }

  @override
  String mediaExtensionSettingsNamed(String name) {
    return '$name settings';
  }

  @override
  String mediaFactEpisodes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count episodes',
      one: '1 episode',
    );
    return '$_temp0';
  }

  @override
  String mediaFactSeasons(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count seasons',
      one: '1 season',
    );
    return '$_temp0';
  }

  @override
  String get mediaFailed => 'Failed';

  @override
  String get mediaFailedLower => 'failed';

  @override
  String mediaFailureThenTrying(String failure, String name) {
    return '$failure · trying $name…';
  }

  @override
  String get mediaFeatured => 'Featured';

  @override
  String get mediaFiller => 'Filler';

  @override
  String get mediaFillerBadge => 'FILLER';

  @override
  String get mediaFilterAny => 'Any';

  @override
  String get mediaFilterCompleted => 'Completed';

  @override
  String get mediaFilterDownloaded => 'Downloaded';

  @override
  String get mediaFilterFormat => 'Format';

  @override
  String get mediaFilterGenre => 'Genre';

  @override
  String get mediaFilterInProgress => 'In progress';

  @override
  String get mediaFilterMovies => 'Movies';

  @override
  String get mediaFilterNotDownloaded => 'Not downloaded';

  @override
  String get mediaFilterNotStarted => 'Not started';

  @override
  String get mediaFilterNotTracked => 'Not tracked';

  @override
  String get mediaFilterOngoing => 'Ongoing';

  @override
  String get mediaFilterSeason => 'Season';

  @override
  String get mediaFilterSeries => 'Series';

  @override
  String get mediaFilterSortDisplay => 'Filter, sort and display';

  @override
  String get mediaFilterYear => 'Year';

  @override
  String get mediaFindOnSources => 'Find on sources';

  @override
  String get mediaFindRepositories => 'Find repositories';

  @override
  String get mediaFindingPeers => 'Finding peers…';

  @override
  String mediaFindingPeersSize(int peers, String size) {
    return 'Finding peers ($peers)… · $size';
  }

  @override
  String get mediaFinished => 'Finished';

  @override
  String get mediaFitFill => 'Fill';

  @override
  String get mediaFitFit => 'Fit';

  @override
  String get mediaFitStretch => 'Stretch';

  @override
  String mediaFolderCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count folders',
      one: '1 folder',
    );
    return '$_temp0';
  }

  @override
  String get mediaFormatMovie => 'Movie';

  @override
  String get mediaFormatMusic => 'Music';

  @override
  String get mediaFormatSpecial => 'Special';

  @override
  String get mediaFormatTvShort => 'TV Short';

  @override
  String mediaForwardSeconds(int seconds) {
    return 'Forward $seconds seconds';
  }

  @override
  String get mediaFoundByTitle => 'Found by title';

  @override
  String mediaFromName(String name) {
    return 'From $name';
  }

  @override
  String get mediaFromTheStream => 'From the stream';

  @override
  String get mediaFullScreen => 'Full screen';

  @override
  String get mediaGenres => 'Genres';

  @override
  String get mediaGestures => 'Gestures';

  @override
  String get mediaGetSources => 'Get sources';

  @override
  String get mediaGettingTorrentInfo => 'Getting torrent info…';

  @override
  String mediaGigabytes(int gb) {
    return '$gb GB';
  }

  @override
  String get mediaGridSize => 'Grid size';

  @override
  String get mediaGroupAnimeSeasons => 'Group anime seasons';

  @override
  String get mediaGroupSeasonsFooter =>
      'One card per franchise in the anime library, continuing the season you watched last.';

  @override
  String get mediaHeaderScrollAway => 'Scroll away';

  @override
  String get mediaHeaderStick => 'Stick';

  @override
  String get mediaHideEpisodes => 'Hide episodes';

  @override
  String get mediaHideFiller => 'Hide filler';

  @override
  String get mediaHideMoviesSpecials => 'Hide movies and specials';

  @override
  String get mediaHideWatched => 'Hide watched';

  @override
  String get mediaImportAdded => 'Added';

  @override
  String get mediaImportAlreadyInLibrary => 'Already in your library';

  @override
  String get mediaImportAnimeFooter =>
      'Each entry goes into Watching, Plan to watch, Completed or On hold, matched to an installed anime source by title, year and MyAnimeList id, and stays linked to the tracker. Dropped entries are skipped.';

  @override
  String get mediaImportAnimeList => 'Import anime list';

  @override
  String get mediaImportAnimeLogIn =>
      'Log in to AniList or MyAnimeList in Settings → Tracking to import your anime lists.';

  @override
  String get mediaImportDoneHeader => 'Done';

  @override
  String get mediaImportDroppedSkipped => 'Dropped (skipped)';

  @override
  String get mediaImportFrom => 'Import from';

  @override
  String get mediaImportMoviesShows => 'Import movies & shows';

  @override
  String get mediaImportNoImdbSkipped => 'Without an IMDb id (skipped)';

  @override
  String get mediaImportNotFound => 'Not found on a source';

  @override
  String get mediaImportTvFooter =>
      'Trakt\'s watched shows and watchlist, or Simkl\'s Watching and Plan to watch, go into your library as Stremio items and stay linked; progress follows from the tracker.';

  @override
  String get mediaImportTvLogIn =>
      'Log in to Trakt or Simkl in Settings → Tracking to import your movies and shows.';

  @override
  String get mediaImportWorksWith =>
      'Importing a list works with AniList and MyAnimeList.';

  @override
  String get mediaImporting => 'Importing…';

  @override
  String get mediaImportingEllipsis => 'Importing…';

  @override
  String mediaImportingProgress(int current, int total) {
    return 'Importing $current of $total';
  }

  @override
  String mediaInCacheNow(String size) {
    return 'In the cache now: $size.';
  }

  @override
  String get mediaInLibrary => 'In library';

  @override
  String mediaInOtherLanguages(int count) {
    return '$count in other languages. Turn on Show all languages.';
  }

  @override
  String get mediaIncognitoNotSaved => 'Incognito: progress isn\'t saved';

  @override
  String get mediaIncrement => 'Increment';

  @override
  String get mediaInfo => 'Info';

  @override
  String get mediaInstall => 'Install';

  @override
  String get mediaInstallSourceHint =>
      'Install a source from Browse → Sources.';

  @override
  String get mediaInstallUnverifiedMessage =>
      'This source comes from a repo Yorin doesn\'t check. Its script runs in its own sandbox, but only install sources you trust.';

  @override
  String get mediaInstallUnverifiedTitle => 'Install an unverified source?';

  @override
  String get mediaInstalled => 'Installed';

  @override
  String mediaInstalledCount(int count) {
    return '$count installed';
  }

  @override
  String mediaInstalledWithUpdates(int installed, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$installed installed · $count updates',
      one: '$installed installed · 1 update',
    );
    return '$_temp0';
  }

  @override
  String get mediaIntro => 'Intro';

  @override
  String get mediaJapanese => 'Japanese';

  @override
  String mediaKbPerSecond(int kb) {
    return '$kb KB/s';
  }

  @override
  String mediaKeptPreviousScript(String error) {
    return 'Kept the previous script: $error';
  }

  @override
  String get mediaKindAnime => 'ANIME';

  @override
  String get mediaKindMovie => 'MOVIE';

  @override
  String mediaKindNotAvailable(String choice) {
    return '$choice not available for this episode';
  }

  @override
  String get mediaKindTvSeries => 'TV SERIES';

  @override
  String get mediaKitsuAiring => 'Airing';

  @override
  String get mediaKitsuFinished => 'Finished';

  @override
  String get mediaKitsuNoEntry => 'Kitsu didn\'t return the new library entry.';

  @override
  String get mediaKitsuNoSearchKey => 'Kitsu didn\'t return a search key.';

  @override
  String mediaKitsuSearchHttp(int status) {
    return 'Kitsu search returned HTTP $status.';
  }

  @override
  String get mediaLangMulti => 'Multi';

  @override
  String get mediaLater => 'Later';

  @override
  String get mediaLatest => 'Latest';

  @override
  String mediaLatestOn(String source) {
    return 'Latest on $source';
  }

  @override
  String get mediaLayoutGrid => 'Grid';

  @override
  String get mediaLayoutList => 'List';

  @override
  String get mediaLayoutSections => 'Sections';

  @override
  String get mediaLayoutTabs => 'Tabs';

  @override
  String get mediaLayoutTitleOnly => 'Title only';

  @override
  String get mediaLess => 'Less';

  @override
  String get mediaLibraryEmptyMessage =>
      'Titles you add from Browse or Discover show here.';

  @override
  String get mediaLibrarySections => 'Library sections';

  @override
  String get mediaLinks => 'Links';

  @override
  String mediaListAnd(String items, String last) {
    return '$items and $last';
  }

  @override
  String get mediaLive => 'LIVE';

  @override
  String get mediaLoadFile => 'Load file…';

  @override
  String get mediaLoading => 'Loading';

  @override
  String get mediaLoadingYourList => 'Loading your list…';

  @override
  String get mediaLockControls => 'Lock controls';

  @override
  String get mediaLogIn => 'Log in';

  @override
  String get mediaLogInAgain => 'Log in again';

  @override
  String get mediaLogInFirst =>
      'Log in to this tracker in Settings → Tracking first.';

  @override
  String get mediaLogInFromSettings => 'Log in from Settings → Tracking';

  @override
  String get mediaLogInToSimkl => 'Log in to Simkl';

  @override
  String mediaLogInToTrack(String trackers) {
    return 'Log in to $trackers to track this title';
  }

  @override
  String get mediaLogInToTrakt => 'Log in to Trakt';

  @override
  String get mediaLogOut => 'Log out';

  @override
  String get mediaLogOutMessage =>
      'Linked titles stay linked here, but stop syncing until you log in again.';

  @override
  String mediaLogOutOf(String tracker) {
    return 'Log out of $tracker?';
  }

  @override
  String get mediaLoggedIn => 'Logged in';

  @override
  String mediaLoggedInAs(String name) {
    return 'Logged in as $name';
  }

  @override
  String mediaLoginExpired(String tracker) {
    return '$tracker login expired. Log in again in Settings → Tracking.';
  }

  @override
  String get mediaLoginExpiredLogInAgain =>
      'Login expired. Log in again from Settings → Tracking';

  @override
  String get mediaLoginExpiredShort => 'Login expired · log in again';

  @override
  String get mediaLongPressSpeed =>
      'Long-press the video to play at 2× while held.';

  @override
  String get mediaManageRepositories => 'Manage repositories';

  @override
  String get mediaManageSources => 'Manage sources';

  @override
  String get mediaMarkAllAsUnwatched => 'Mark all as unwatched';

  @override
  String get mediaMarkAllAsWatched => 'Mark all as watched';

  @override
  String get mediaMarkAsUnwatched => 'Mark as unwatched';

  @override
  String get mediaMarkAsWatched => 'Mark as watched';

  @override
  String get mediaMarkPreviousAsWatched => 'Mark previous as watched';

  @override
  String get mediaMarkUnwatched => 'Mark unwatched';

  @override
  String get mediaMarkWatched => 'Mark watched';

  @override
  String get mediaMatchWithAniList => 'Match with AniList';

  @override
  String mediaMatchedEntry(String title, String source) {
    return 'Matched: $title · $source';
  }

  @override
  String mediaMatchedOn(String source) {
    return 'Matched on $source';
  }

  @override
  String get mediaMatchedThroughAniList => 'Matched through AniList';

  @override
  String get mediaMihonRepo =>
      'This is a Mihon manga extension repository. Add it under Sources > Manga, not here.';

  @override
  String mediaMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String mediaMinutesShort(int minutes) {
    return '$minutes min';
  }

  @override
  String get mediaModeAnime => 'Anime';

  @override
  String get mediaModeBooks => 'Books';

  @override
  String get mediaModeManga => 'Manga';

  @override
  String get mediaModeMoviesTv => 'Movies & TV';

  @override
  String get mediaMore => 'More';

  @override
  String mediaMoreInOtherLanguages(int count) {
    return '$count more in other languages';
  }

  @override
  String get mediaMoreInSettings => 'More in Settings → Watching.';

  @override
  String get mediaMoreText => 'More';

  @override
  String get mediaMorning => 'Morning';

  @override
  String get mediaMoveToAnime => 'Move to Anime';

  @override
  String get mediaMovie => 'Movie';

  @override
  String get mediaMoviesAndMore => 'Movies & more';

  @override
  String get mediaMoviesTv => 'Movies, TV';

  @override
  String get mediaMoviesTvHeader => 'Movies & TV';

  @override
  String get mediaNameTaken => 'That name is taken';

  @override
  String get mediaNameTakenMessage => 'Another category already has this name.';

  @override
  String mediaNamesAnd(String items, String last) {
    return '$items & $last';
  }

  @override
  String get mediaNeedsHeadersHereOnly =>
      'This stream needs headers, so it can only play here';

  @override
  String get mediaNeedsRequestHeaders =>
      'This stream needs request headers, which other apps can\'t send.';

  @override
  String get mediaNeedsTorrentEngine => 'This stream needs the torrent engine';

  @override
  String get mediaNeedsUpdate => 'Needs update';

  @override
  String get mediaNetCannotConnect => 'Could not connect to the server.';

  @override
  String get mediaNetHostNotFound =>
      'A server with the specified hostname could not be found.';

  @override
  String get mediaNetSsl =>
      'An SSL error has occurred and a secure connection to the server cannot be made.';

  @override
  String get mediaNetTimedOut => 'The request timed out.';

  @override
  String get mediaNever => 'Never';

  @override
  String get mediaNewCategory => 'New category';

  @override
  String get mediaNewEpisodesBadge => 'New episodes badge';

  @override
  String mediaNewEpisodesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new episodes',
      one: '1 new episode',
    );
    return '$_temp0';
  }

  @override
  String get mediaNewestFirst => 'Newest first';

  @override
  String get mediaNext => 'Next';

  @override
  String get mediaNextCategory => 'Next category';

  @override
  String get mediaNextEpisode => 'Next episode';

  @override
  String get mediaNoAddonShowInfo =>
      'No add-on gives show info. Add Cinemeta back in Sources.';

  @override
  String get mediaNoAnimeMatchFilters =>
      'No anime in your library match the filters.';

  @override
  String get mediaNoAnimeSourcesYet => 'No anime sources yet';

  @override
  String get mediaNoAnimeYet => 'No anime yet';

  @override
  String get mediaNoCategories => 'No categories';

  @override
  String get mediaNoDownloadableStream => 'No downloadable stream';

  @override
  String get mediaNoEpisodesMatch => 'No episodes match';

  @override
  String get mediaNoEpisodesYet => 'No episodes yet';

  @override
  String get mediaNoHomePage =>
      'This source has no home page. Search for a title.';

  @override
  String get mediaNoImdbId => 'No IMDb id for this title';

  @override
  String get mediaNoImdbIdDetail =>
      'OpenSubtitles finds subtitles by IMDb id. Titles from Stremio add-ons and Cinemeta have one.';

  @override
  String get mediaNoInstalledSourceHasTitle =>
      'None of your installed sources has this title yet.';

  @override
  String get mediaNoMatches => 'No matches';

  @override
  String get mediaNoMoviePlugins =>
      'This repository has no plugins for movies or TV shows';

  @override
  String get mediaNoNextEpisode => 'No next episode';

  @override
  String get mediaNoPlayableStreams => 'This episode has no playable streams.';

  @override
  String get mediaNoPluginRepoAtLink =>
      'No plugin repository found at this link.';

  @override
  String get mediaNoPlugins => 'No plugins';

  @override
  String get mediaNoPluginsMessage =>
      'Plugins find streams for movies and TV episodes. Add a repository by its link.';

  @override
  String get mediaNoRepositories => 'No repositories';

  @override
  String get mediaNoRepositoriesYet =>
      'No extension repositories yet. Add one by pasting its URL.';

  @override
  String get mediaNoResults => 'No results';

  @override
  String mediaNoResultsFor(String query) {
    return 'No results for “$query”';
  }

  @override
  String mediaNoResultsOn(String source) {
    return 'No results on $source.';
  }

  @override
  String get mediaNoShowsMatchFilters =>
      'No shows or movies in your library match the filters.';

  @override
  String get mediaNoShowsYet => 'No shows or movies yet';

  @override
  String mediaNoSourceCouldPlay(String episode) {
    return 'No source could play $episode';
  }

  @override
  String get mediaNoSources => 'No sources';

  @override
  String get mediaNoStreamAddonYet =>
      'No stream add-on yet: paste an add-on\'s install link';

  @override
  String get mediaNoStreamForThis =>
      'None of your sources or add-ons has a stream for this.';

  @override
  String get mediaNoStreamWouldPlay => 'None of the streams would play.';

  @override
  String get mediaNoStreams => 'No streams';

  @override
  String get mediaNoStreamsAddHint =>
      'Add a Stremio add-on or a plugin in Sources to find streams.';

  @override
  String mediaNoStreamsFor(String episode) {
    return 'This source has no streams for $episode.';
  }

  @override
  String get mediaNoStreamsForEpisode => 'No streams for this episode.';

  @override
  String mediaNoStreamsFrom(String names) {
    return 'No streams from $names';
  }

  @override
  String get mediaNoStreamsFromAddons =>
      'None of your add-ons or plugins has a stream for this.';

  @override
  String get mediaNoStreamsYet => 'No streams yet.';

  @override
  String mediaNoSubtitleFileIn(String name) {
    return 'No subtitle file in $name';
  }

  @override
  String get mediaNoSubtitles => 'No subtitles';

  @override
  String get mediaNoTmdbOrImdb => 'This title has no TMDB or IMDb id';

  @override
  String get mediaNoVpnDetected =>
      'No VPN detected: torrent streams stay hidden';

  @override
  String mediaNoneMatchFilters(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'None of its $count streams match the filters',
      one: 'None of its 1 streams match the filters',
    );
    return '$_temp0';
  }

  @override
  String get mediaNoneOfYourTitlesAir => 'None of your titles air this day';

  @override
  String mediaNotAvailableOn(String platform) {
    return 'Not available on $platform';
  }

  @override
  String get mediaNotChecked => 'Not checked';

  @override
  String get mediaNotDownloaded => 'Not downloaded';

  @override
  String mediaNotEnoughSpace(String size) {
    return 'Not enough free space for this video ($size). Free up space or pick a smaller file.';
  }

  @override
  String mediaNotEnoughSpaceFree(String size, String free) {
    return 'Not enough free space for this video ($size, $free free). Free up space or pick a smaller file.';
  }

  @override
  String get mediaNotLoggedIn => 'Not logged in';

  @override
  String get mediaNotMatched => 'Not matched';

  @override
  String get mediaNotMatchedFooter =>
      'Search for these in Browse; adding one and tracking it links it to the same entry.';

  @override
  String get mediaNotNow => 'Not now';

  @override
  String mediaNotOnSource(String source) {
    return 'Not on $source';
  }

  @override
  String get mediaNotOnYourSources => 'Not on your sources yet';

  @override
  String mediaNotPluginManifest(String why) {
    return 'That is not a plugin repository manifest: $why';
  }

  @override
  String get mediaNotRightChooseAnother => 'Not right? Choose another';

  @override
  String get mediaNotSet => 'Not set';

  @override
  String get mediaNotStarted => 'Not started';

  @override
  String get mediaNotStreamingCellular => 'Not streaming on cellular.';

  @override
  String mediaNotSubtitleFile(String name) {
    return '$name isn\'t a subtitle file';
  }

  @override
  String get mediaNotUsableRepo =>
      'This link isn\'t a repository Yorin can use. Paste a Nuvio manifest.json, a SkyStream repo.json or a bundle of repositories.';

  @override
  String get mediaNotWatched => 'Not watched';

  @override
  String get mediaNothingAirsThisDay => 'Nothing airs this day';

  @override
  String get mediaNothingAirsThisWeek => 'Nothing else airs this week.';

  @override
  String get mediaNothingAirsToday => 'Nothing else airs today.';

  @override
  String get mediaNothingHereYet => 'Nothing here yet';

  @override
  String get mediaNothingInYourLanguages => 'Nothing in your languages';

  @override
  String get mediaNothingMatches => 'Nothing matches';

  @override
  String get mediaNothingNewToDownload => 'Nothing new to download';

  @override
  String get mediaNothingSavedYet => 'Nothing saved yet';

  @override
  String get mediaNothingSimilar => 'Nothing similar found yet';

  @override
  String get mediaNothingToPlay =>
      'Nothing to play: open a video from a source.';

  @override
  String get mediaNotificationsOff =>
      'Notifications are off for Yorin. Turn them on in Settings to get reminders.';

  @override
  String get mediaNowPlaying => 'Now playing';

  @override
  String get mediaOldestFirst => 'Oldest first';

  @override
  String get mediaOnCellular => 'You\'re on cellular';

  @override
  String get mediaOnboardingListsDetail =>
      'Already on AniList or MyAnimeList? Track your library imports your anime list and keeps it in sync as you watch.';

  @override
  String get mediaOnboardingListsTitle => 'Bring your lists';

  @override
  String get mediaOnboardingModesDetail =>
      'The chip at the top of Library, Recents, Browse and Search switches between Manga, Anime and Movies & TV. Each mode keeps its own place.';

  @override
  String get mediaOnboardingModesTitle => 'Switch modes anytime';

  @override
  String get mediaOnboardingReadyDetail =>
      'Browse › Discover has what\'s trending, this season and what airs today, plus picks based on what you finish.';

  @override
  String get mediaOnboardingReadyTitle => 'You\'re ready';

  @override
  String get mediaOnboardingSourcesAnime =>
      'Anime comes from sources you install in Sources. Install one or two to start watching.';

  @override
  String get mediaOnboardingSourcesMovies =>
      'Movies and shows come from Stremio add-ons you add by URL. Cinemeta and OpenSubtitles come built in.';

  @override
  String get mediaOnboardingSourcesTitle => 'Add your sources';

  @override
  String get mediaOnline => 'Online';

  @override
  String get mediaOnlineSubtitles => 'Online subtitles';

  @override
  String mediaOnlyTorrents(int count) {
    return 'Only torrent streams were found ($count). Torrents play peer to peer and can\'t be downloaded. Connect TorBox to download torrents it has cached, or add a web stream add-on.';
  }

  @override
  String get mediaOnlyWithVpn => 'Only with a VPN';

  @override
  String get mediaOpenAddonsPlugins => 'Open Add-ons and plugins';

  @override
  String mediaOpenInApp(String app) {
    return 'Open in $app';
  }

  @override
  String get mediaOpenInBrowser => 'Open in browser';

  @override
  String get mediaOpenInEllipsis => 'Open in…';

  @override
  String get mediaOpenInWebView => 'Open in WebView';

  @override
  String get mediaOpenOnAniList => 'Open on AniList';

  @override
  String get mediaOpenSimklPin => 'Open simkl.com/pin';

  @override
  String mediaOpenSubtitlesNone(String episode) {
    return 'OpenSubtitles has no subtitles for $episode.';
  }

  @override
  String get mediaOpenTracking => 'Open tracking';

  @override
  String get mediaOpenTrackingSettings => 'Open tracking settings';

  @override
  String get mediaOpenTraktForCode => 'Open Trakt to get a code';

  @override
  String mediaOpensEntryOn(String tracker) {
    return 'Opens the entry on $tracker';
  }

  @override
  String mediaOpensTitle(String title) {
    return 'Opens $title';
  }

  @override
  String get mediaOptionKind => 'Kind';

  @override
  String get mediaOptionLayout => 'Layout';

  @override
  String get mediaOptionsFilter => 'Filter';

  @override
  String get mediaOptionsFollowDefault =>
      'This title follows your default options.';

  @override
  String get mediaOptionsLayout => 'Layout';

  @override
  String get mediaOptionsSavedForTitle =>
      'These options are saved for this title.';

  @override
  String get mediaOptionsShow => 'Show';

  @override
  String get mediaOptionsSort => 'Sort';

  @override
  String get mediaOther => 'Other';

  @override
  String mediaOtherwiseOnly(String languages) {
    return 'Otherwise only $languages';
  }

  @override
  String get mediaOutro => 'Outro';

  @override
  String mediaP2PDetail(String detail) {
    return 'P2P · $detail';
  }

  @override
  String mediaP2PFailed(String message) {
    return 'P2P failed: $message';
  }

  @override
  String mediaP2PFailedLooking(String message) {
    return 'P2P failed: $message · looking for other sources…';
  }

  @override
  String mediaP2PFailedTrying(String message, String name) {
    return 'P2P failed: $message · trying $name…';
  }

  @override
  String mediaPageOf(int page, int count) {
    return 'Page $page of $count';
  }

  @override
  String get mediaPaste => 'Paste';

  @override
  String get mediaPasteCodeInstead => 'Paste a code instead';

  @override
  String get mediaPasteRepoHint =>
      'Paste a plugin repository\'s link: a Nuvio manifest.json, a SkyStream repo.json, a bundle of repositories, or a GitHub repository page. CloudStream repositories can\'t be added: their extensions are Android code.';

  @override
  String get mediaPause => 'Pause';

  @override
  String get mediaPaused => 'Paused';

  @override
  String get mediaPeerToPeerP2P => 'Peer-to-peer (P2P)';

  @override
  String get mediaPeerToPeerTorrent => 'Peer-to-peer torrent';

  @override
  String mediaPeerToPeerTorrentStatus(String status) {
    return 'Peer-to-peer torrent. $status';
  }

  @override
  String mediaPeersRate(int count, String rate) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count peers · $rate/s',
      one: '1 peer · $rate/s',
    );
    return '$_temp0';
  }

  @override
  String mediaPercentWatched(int percent) {
    return '$percent percent watched';
  }

  @override
  String get mediaPickEntryLater =>
      'Pick the entry on the title\'s page when you\'re done watching';

  @override
  String get mediaPickedBefore => 'Picked before';

  @override
  String mediaPickedStreamFailed(String message, String name) {
    return 'The stream you picked didn\'t start ($message) · trying $name…';
  }

  @override
  String get mediaPickingFilesUnavailable =>
      'Picking files is not available here';

  @override
  String get mediaPictureInPicture => 'Picture in Picture';

  @override
  String mediaPlanAdded(String title) {
    return 'Added $title to Plan to watch';
  }

  @override
  String mediaPlanAddedOnAniList(String title) {
    return 'None of your sources has $title yet, so it\'s on your AniList Planning list';
  }

  @override
  String mediaPlanAlready(String title) {
    return '$title is already in your library';
  }

  @override
  String mediaPlanName(String plan) {
    return '$plan plan';
  }

  @override
  String mediaPlanNotFound(String title) {
    return 'Couldn\'t find $title on your sources. Use Find on sources, or log in to AniList to plan it there.';
  }

  @override
  String get mediaPlanToWatch => 'Plan to watch';

  @override
  String mediaPlanUntil(String plan, DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat(
      'd MMM y',
      localeName,
    );
    final String dateString = dateDateFormat.format(date);

    return '$plan · until $dateString';
  }

  @override
  String get mediaPlay => 'Play';

  @override
  String get mediaPlayBestMatch => 'Play best match';

  @override
  String get mediaPlayBestMatchDetail =>
      'The best stream from your sources and add-ons';

  @override
  String mediaPlayEpisode(String episode) {
    return 'Play $episode';
  }

  @override
  String get mediaPlayFromStart => 'Play from the start';

  @override
  String get mediaPlayNow => 'Play now';

  @override
  String get mediaPlayStartsFooter =>
      'Play starts on the last source you used. Pick another one for this episode here.';

  @override
  String get mediaPlayWatched => 'Play · Watched';

  @override
  String get mediaPlayback => 'Playback';

  @override
  String mediaPlaybackFailed(String message) {
    return 'Playback failed: $message';
  }

  @override
  String get mediaPlaybackPosition => 'Playback position';

  @override
  String get mediaPlayer => 'Player';

  @override
  String get mediaPlayerSettings => 'Player settings';

  @override
  String mediaPlayerTimeOf(String elapsed, String total) {
    return '$elapsed of $total';
  }

  @override
  String get mediaPlayingBadge => 'Playing';

  @override
  String get mediaPlayingFrom => 'Playing from';

  @override
  String mediaPlayingFromSpoken(String source) {
    return 'Playing from $source';
  }

  @override
  String mediaPluginCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count plugins',
      one: '1 plugin',
    );
    return '$_temp0';
  }

  @override
  String get mediaPluginRepoScheme =>
      'Plugin repositories must be http or https links';

  @override
  String mediaPluginReposAdded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count plugin repositories added.',
      one: 'Plugin repository added.',
    );
    return '$_temp0';
  }

  @override
  String get mediaPluginRepositoryFallback => 'Plugin repository';

  @override
  String get mediaPlugins => 'Plugins';

  @override
  String get mediaPluginsDeleted =>
      'Its plugins and their scripts are deleted.';

  @override
  String mediaPluginsHidden(int count) {
    return ' ($count not available on this device or turned off)';
  }

  @override
  String get mediaPluginsNoneYet =>
      'None yet: paste a plugin repository\'s link';

  @override
  String get mediaPluginsNote =>
      'Plugins are code you choose to install from a repository. Yorin doesn\'t check them; they run in a sandbox with network access only. Only add repositories you trust.';

  @override
  String get mediaPluginsPurpose =>
      'Extra stream finders for movies, shows and anime';

  @override
  String get mediaPluginsTitle => 'Plugins (Nuvio & SkyStream)';

  @override
  String get mediaPlus85s => '+85s';

  @override
  String mediaPoints(int size) {
    return '$size pt';
  }

  @override
  String get mediaPosition => 'Position';

  @override
  String get mediaPreview => 'Preview';

  @override
  String get mediaPreviousCategory => 'Previous category';

  @override
  String get mediaPreviousEpisode => 'Previous episode';

  @override
  String mediaProviderNotStarted(String why) {
    return 'The provider could not be started: $why';
  }

  @override
  String get mediaProviderStopped =>
      'Stopped: the other providers had already answered';

  @override
  String mediaProviderTookLonger(int seconds) {
    return 'The provider took longer than $seconds s';
  }

  @override
  String mediaProviderUnexpected(String why) {
    return 'The provider returned unexpected data: $why';
  }

  @override
  String get mediaProviderUnexpectedPlain =>
      'The provider returned unexpected data';

  @override
  String get mediaPullToCheckAgain => 'Pull to check again.';

  @override
  String get mediaQuality => 'Quality';

  @override
  String get mediaQualityAuto => 'Auto';

  @override
  String get mediaQualityDefault => 'Default';

  @override
  String mediaQualityValue(String quality) {
    return 'Quality: $quality';
  }

  @override
  String mediaRated(String rating) {
    return 'rated $rating';
  }

  @override
  String mediaRatedOn(String rating, String source) {
    return 'Rated $rating on $source';
  }

  @override
  String get mediaRecap => 'Recap';

  @override
  String get mediaRecommendToFriend => 'Recommend to a friend';

  @override
  String get mediaRefresh => 'Refresh';

  @override
  String get mediaRelated => 'Related';

  @override
  String get mediaRemindMe => 'Remind me';

  @override
  String get mediaReminderOn => 'Reminder on. Tap to cancel.';

  @override
  String get mediaRemoveApiKey => 'Remove API key';

  @override
  String get mediaRemoveFromContinueWatching => 'Remove from Continue watching';

  @override
  String get mediaRemoveFromLibrary => 'Remove from library';

  @override
  String get mediaRemoveHereOnly => 'Remove here only';

  @override
  String get mediaRemoveKeepSources => 'Remove, keep the sources';

  @override
  String get mediaRemoveRepoMessage =>
      'Library titles from these sources stay in your library.';

  @override
  String mediaRemoveRepoTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String get mediaRemoveThisRepository => 'Remove this repository?';

  @override
  String mediaRemoveTitleFromContinueWatching(String title) {
    return 'Remove $title from Continue watching';
  }

  @override
  String mediaRemoveWithSources(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Remove and its $count installed sources',
      one: 'Remove and its 1 installed source',
    );
    return '$_temp0';
  }

  @override
  String mediaRemovedFromContinueWatching(String title) {
    return 'Removed $title from Continue watching';
  }

  @override
  String get mediaRename => 'Rename';

  @override
  String get mediaRenameCategory => 'Rename category';

  @override
  String get mediaRenamesCategory => 'Renames the category';

  @override
  String get mediaRenamesCategoryShowIn =>
      'Renames the category. More actions: show in Anime, Movies and TV, or both.';

  @override
  String get mediaRepoDuplicate => 'That repo is already added.';

  @override
  String get mediaRepoEmpty => 'Paste a repo address.';

  @override
  String get mediaRepoFieldFooter =>
      'Paste the URL of an extension repository. media.json and Zangetsu-format repos both work. Zangetsu sources show an Unverified badge.';

  @override
  String get mediaRepoInvalid => 'That doesn\'t look like a web address.';

  @override
  String mediaRepoProviderCount(int repos, int providers) {
    String _temp0 = intl.Intl.pluralLogic(
      repos,
      locale: localeName,
      other: '$repos repositories',
      one: '1 repository',
    );
    String _temp1 = intl.Intl.pluralLogic(
      providers,
      locale: localeName,
      other: '$providers providers',
      one: '1 provider',
    );
    return '$_temp0 · $_temp1';
  }

  @override
  String get mediaRepoShiori => 'Shiori · verified';

  @override
  String get mediaRepoZangetsu => 'Zangetsu format · unverified';

  @override
  String get mediaRepositories => 'Repositories';

  @override
  String get mediaReset => 'Reset';

  @override
  String get mediaResetSync => 'Reset';

  @override
  String get mediaResetToDefault => 'Reset to default';

  @override
  String get mediaResume => 'Resume';

  @override
  String mediaResumeEpisode(String episode) {
    return 'Resume $episode';
  }

  @override
  String mediaResumeTimeLeft(String time) {
    return 'Resume · $time left';
  }

  @override
  String get mediaResumeWhereLeft => 'Resume where you left off';

  @override
  String mediaResumedAt(String time) {
    return 'Resumed at $time';
  }

  @override
  String get mediaReverseOrder => 'Reverse order';

  @override
  String get mediaRowAiringToday => 'Airing today';

  @override
  String get mediaRowBecauseYouWatched => 'Because you watched';

  @override
  String get mediaRowFeatured => 'Featured';

  @override
  String get mediaRowPopular => 'Popular';

  @override
  String get mediaRowThisSeason => 'This season';

  @override
  String get mediaRowTopRated => 'Top rated';

  @override
  String get mediaRowTrendingNow => 'Trending now';

  @override
  String get mediaSaved => 'Saved';

  @override
  String get mediaSchedule => 'Schedule';

  @override
  String get mediaScheduleAll => 'All';

  @override
  String get mediaScheduleCaption => 'Today, then this week';

  @override
  String get mediaScheduleMyLibrary => 'My library';

  @override
  String get mediaScore => 'Score';

  @override
  String get mediaScriptNotSaved => 'The script could not be saved';

  @override
  String get mediaSearch => 'Search';

  @override
  String get mediaSearchEpisodes => 'Search episodes';

  @override
  String mediaSearchName(String name) {
    return 'Search $name';
  }

  @override
  String get mediaSearchOnline => 'Search online';

  @override
  String get mediaSearchOtherSources => 'Search other sources';

  @override
  String get mediaSearchSources => 'Search sources';

  @override
  String get mediaSearchTheseStreams => 'Search these streams';

  @override
  String get mediaSearchToStart => 'Search to start';

  @override
  String mediaSearchTracker(String tracker) {
    return 'Search $tracker';
  }

  @override
  String get mediaSearchesForTitle => 'Searches for this title';

  @override
  String get mediaSearchingOpenSubtitles => 'Searching OpenSubtitles…';

  @override
  String get mediaSeason => 'Season';

  @override
  String mediaSeasonEpisodes(String season, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count episodes',
      one: '1 episode',
    );
    return '$season, $_temp0';
  }

  @override
  String get mediaSeasonFall => 'Fall';

  @override
  String mediaSeasonNumber(String number) {
    return 'Season $number';
  }

  @override
  String mediaSeasonPart(String number, String part) {
    return 'Season $number, part $part';
  }

  @override
  String get mediaSeasonSpring => 'Spring';

  @override
  String get mediaSeasonSummer => 'Summer';

  @override
  String get mediaSeasonWinter => 'Winter';

  @override
  String get mediaSeasons => 'Seasons';

  @override
  String mediaSecondsShort(int seconds) {
    return '$seconds s';
  }

  @override
  String get mediaSectionsHeader => 'Sections';

  @override
  String get mediaSectionsNone => 'None';

  @override
  String get mediaSectionsShownOne => '1 shown';

  @override
  String get mediaSeeAll => 'See all';

  @override
  String get mediaSeeAllClearFilters => 'Clear filters';

  @override
  String mediaSeeAllDecade(String decade) {
    return '${decade}s';
  }

  @override
  String get mediaSeeAllEmptyGenreMessage => 'Try another genre.';

  @override
  String get mediaSeeAllEmptyListMessage => 'There\'s nothing in this list.';

  @override
  String get mediaSeeAllEmptyMessage => 'Try another year or genre.';

  @override
  String get mediaSeeAllEmptyTitle => 'No titles match these filters';

  @override
  String mediaSeeAllEnd(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'End of the list · $count titles',
      one: 'End of the list · 1 title',
    );
    return '$_temp0';
  }

  @override
  String get mediaSeeAllPressBack => 'Press Back to return to the top';

  @override
  String get mediaSeeAllSort => 'Sort';

  @override
  String mediaSeeAllSourceError(String source) {
    return '$source didn\'t answer. Check your connection and try again.';
  }

  @override
  String get mediaSeeAllType => 'Type';

  @override
  String mediaSeenOfTotalWatched(int seen, int total) {
    return '$seen/$total watched';
  }

  @override
  String get mediaSelect => 'Select';

  @override
  String get mediaSelectAll => 'Select all';

  @override
  String get mediaSelectEpisodes => 'Select episodes';

  @override
  String get mediaSelected => 'Selected';

  @override
  String mediaSelectedCount(int count) {
    return '$count selected';
  }

  @override
  String get mediaServer => 'Server';

  @override
  String mediaServerCount(int count) {
    return '$count servers';
  }

  @override
  String get mediaServersNoneYet =>
      'None yet: sign in to your server or add a shared folder';

  @override
  String get mediaServersPurpose =>
      'Your own Jellyfin, Emby, NAS/PC folders (WebDAV, SMB) or Suwayomi server for manga';

  @override
  String get mediaSetFinishedDate => 'Set finished date';

  @override
  String get mediaSetStartedDate => 'Set started date';

  @override
  String get mediaSettings => 'Settings';

  @override
  String get mediaShare => 'Share';

  @override
  String get mediaShelfAll => 'All';

  @override
  String get mediaShelfMovies => 'Movies';

  @override
  String get mediaShelfShows => 'Shows';

  @override
  String mediaShowAllCount(int count) {
    return 'Show all $count';
  }

  @override
  String get mediaShowAllLanguages => 'Show all languages';

  @override
  String get mediaShowCountsOnCategories => 'Show counts on categories';

  @override
  String get mediaShowEpisodes => 'Show episodes';

  @override
  String get mediaShowFewer => 'Show fewer';

  @override
  String mediaShowMoviesSpecials(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Show $count movies and specials',
      one: 'Show 1 movies and specials',
    );
    return '$_temp0';
  }

  @override
  String get mediaShowNumberOfItems => 'Show number of items';

  @override
  String get mediaShowSeasonsAsCards => 'Show seasons as cards';

  @override
  String get mediaShowSeasonsAsText => 'Show seasons as text';

  @override
  String get mediaShowingEveryLanguage =>
      'Showing every language for this video';

  @override
  String get mediaShowsWholeDescription => 'Shows the whole description';

  @override
  String get mediaSignedIn => 'Signed in';

  @override
  String get mediaSignedOut => 'Signed out';

  @override
  String get mediaSimklDeclined => 'The Simkl login was declined.';

  @override
  String get mediaSimklNoCode => 'Simkl didn\'t return a code.';

  @override
  String get mediaSimklUnknownTitle =>
      'Simkl doesn\'t know this title any more.';

  @override
  String get mediaSingleQuality => 'This stream has a single quality.';

  @override
  String get mediaSize => 'Size';

  @override
  String get mediaSkip => 'Skip';

  @override
  String get mediaSkipFillerAutoplay => 'Skip filler on autoplay';

  @override
  String get mediaSkipModeAuto => 'Auto';

  @override
  String get mediaSkipModeButton => 'Button';

  @override
  String get mediaSkippedIntro => 'Skipped intro';

  @override
  String get mediaSkippedOutro => 'Skipped outro';

  @override
  String get mediaSkippedRecap => 'Skipped recap';

  @override
  String get mediaSleep => 'Sleep';

  @override
  String get mediaSleepOn => 'Sleep on';

  @override
  String get mediaSleepTimer => 'Sleep timer';

  @override
  String get mediaSleepTimerOff => 'Sleep timer off';

  @override
  String get mediaSleepTimerPaused => 'Sleep timer: paused';

  @override
  String get mediaSleepTimerStopped => 'Sleep timer: stopped';

  @override
  String mediaSleepTimerValue(String value) {
    return 'Sleep timer: $value';
  }

  @override
  String get mediaSomeTitles => 'Some titles';

  @override
  String get mediaSomethingWentWrong => 'Something went wrong.';

  @override
  String get mediaSomethingWentWrongTitle => 'Something went wrong';

  @override
  String get mediaSortBy => 'Sort by';

  @override
  String get mediaSortDateAdded => 'Date added';

  @override
  String get mediaSortFooter =>
      'Sorts every category. Each category header can also pick its own sort.';

  @override
  String get mediaSortLastWatched => 'Last watched';

  @override
  String mediaSortName(String name) {
    return 'Sort $name';
  }

  @override
  String get mediaSortNewEpisodes => 'New episodes';

  @override
  String get mediaSortNewest => 'Newest';

  @override
  String get mediaSortPopular => 'Popular';

  @override
  String get mediaSortTitle => 'Title';

  @override
  String get mediaSortTopRated => 'Top rated';

  @override
  String get mediaSortTrending => 'Trending';

  @override
  String mediaSortValue(String sort, String direction) {
    return '$sort, $direction';
  }

  @override
  String get mediaSourceChange => 'Change';

  @override
  String get mediaSourceChecking => 'Checking…';

  @override
  String mediaSourceCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count servers',
      one: '1 server',
    );
    return '$_temp0';
  }

  @override
  String mediaSourceFailover(String from, String episode, String to) {
    return '$from couldn\'t play $episode · Playing from $to instead';
  }

  @override
  String get mediaSourceFallback => 'Source';

  @override
  String mediaSourceHasEpisode(String episode) {
    return 'Has $episode';
  }

  @override
  String get mediaSourceKindExtension => 'Extension';

  @override
  String mediaSourceLacksEpisode(String episode) {
    return 'Doesn\'t have $episode';
  }

  @override
  String mediaSourceLacksTitle(String title) {
    return 'This source doesn\'t have $title.';
  }

  @override
  String get mediaSourceLower => 'source';

  @override
  String get mediaSourceNotInstalled => 'This source is not installed.';

  @override
  String get mediaSourceNotInstalledName => 'Source not installed';

  @override
  String get mediaSourceNotInstalledShort => 'This source isn\'t installed.';

  @override
  String get mediaSourceServers => 'Servers';

  @override
  String get mediaSourceSettings => 'Source settings';

  @override
  String mediaSourceStatusServers(String quality, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count servers',
      one: '1 server',
    );
    return '$quality · $_temp0';
  }

  @override
  String get mediaSources => 'Sources';

  @override
  String get mediaSourcesFooter =>
      'Sources are installed from repositories: add a repository\'s link, then install its sources here.';

  @override
  String get mediaSourcesNoneYet =>
      'None yet: add a repository, then install its sources';

  @override
  String get mediaSourcesPurpose =>
      'Anime and manga websites, installed from repositories';

  @override
  String get mediaSpecials => 'Specials';

  @override
  String get mediaSpeed => 'Speed';

  @override
  String get mediaStartOver => 'Start over';

  @override
  String get mediaStartWatching => 'Start watching';

  @override
  String get mediaStarted => 'Started';

  @override
  String get mediaStartingTorrent => 'Starting the torrent…';

  @override
  String get mediaStatus => 'Status';

  @override
  String get mediaStatusCompleted => 'Completed';

  @override
  String get mediaStatusDropped => 'Dropped';

  @override
  String get mediaStatusOnHold => 'On hold';

  @override
  String get mediaStatusPaused => 'Paused';

  @override
  String get mediaStatusPlanToWatch => 'Plan to watch';

  @override
  String get mediaStatusRewatching => 'Rewatching';

  @override
  String get mediaStatusWatching => 'Watching';

  @override
  String mediaStillSearching(String names) {
    return 'Still searching: $names';
  }

  @override
  String mediaStillSearchingMore(String names, int count) {
    return 'Still searching: $names and $count more';
  }

  @override
  String get mediaStillSearchingOther => 'Still searching other sources…';

  @override
  String get mediaStop => 'Stop';

  @override
  String get mediaStream => 'Stream';

  @override
  String get mediaStreamAddressInvalid => 'The stream address is not valid';

  @override
  String get mediaStreamDroppedReconnecting => 'Stream dropped · reconnecting';

  @override
  String mediaStreamDroppedTrying(String name) {
    return 'Stream dropped · trying $name';
  }

  @override
  String get mediaStreamEndedEarly => 'The stream ended early';

  @override
  String get mediaStreamFallback => 'Stream';

  @override
  String get mediaStreamStalled => 'The stream stalled';

  @override
  String get mediaStreamTooLong => 'The stream took too long to start';

  @override
  String get mediaStreamingSetup => 'Streaming setup';

  @override
  String get mediaStreamingSetupFooter =>
      'Torrents are listed after web and debrid streams; one plays only when you pick it.';

  @override
  String get mediaStreamingSetupPurpose =>
      'Torrent streaming and TorBox (debrid)';

  @override
  String get mediaStreams => 'Streams';

  @override
  String get mediaStremioAddons => 'Stremio add-ons';

  @override
  String get mediaStyleSizePosition => 'Style, size and position';

  @override
  String get mediaSub => 'Sub';

  @override
  String get mediaSubDub => 'Sub / Dub';

  @override
  String get mediaSubtitlePreview => 'Subtitle preview';

  @override
  String get mediaSubtitleSample1 =>
      'I\'ll keep walking until I reach the end.';

  @override
  String get mediaSubtitleSample2 => 'Even if it takes a thousand years.';

  @override
  String get mediaSubtitleSeen => 'Subtitle seen';

  @override
  String get mediaSubtitleStyle => 'Subtitle style';

  @override
  String get mediaSubtitles => 'Subtitles';

  @override
  String get mediaSubtitlesFallback => 'Subtitles';

  @override
  String mediaSubtitlesNoLines(String name) {
    return '$name has no lines';
  }

  @override
  String get mediaSubtitlesOff => 'Subtitles off';

  @override
  String mediaSubtitlesSynced(String offset) {
    return 'Subtitles synced · $offset s';
  }

  @override
  String mediaSubtitlesSyncedSpeed(String offset, String speed) {
    return 'Subtitles synced · $offset s · speed $speed×';
  }

  @override
  String mediaSubtitlesValue(String name) {
    return 'Subtitles: $name';
  }

  @override
  String mediaSubtitlesValueOpenSubtitles(String name) {
    return 'Subtitles: $name · OpenSubtitles';
  }

  @override
  String mediaSuwayomiServers(int count) {
    return '$count Suwayomi servers';
  }

  @override
  String get mediaSwitchModesHere => 'Switch modes here';

  @override
  String mediaSwitchModesHereLabel(String tip) {
    return 'Switch modes here. $tip';
  }

  @override
  String get mediaSwitchSourceForShow => 'Switch source for this show';

  @override
  String get mediaSwitching => 'Switching…';

  @override
  String get mediaSyncHint =>
      'Out of sync? Tap Voice heard when a line is spoken and Subtitle seen when it shows, in either order. Do it again a few minutes later to fix drift too.';

  @override
  String get mediaSyncHintSubtitle =>
      'Now tap Subtitle seen when its subtitle appears.';

  @override
  String get mediaSyncHintVoice =>
      'Now tap Voice heard when the line is spoken.';

  @override
  String get mediaSyncStateFailed => 'sync failed';

  @override
  String get mediaSyncStateSynced => 'synced';

  @override
  String get mediaSyncStateSyncing => 'syncing';

  @override
  String get mediaSyncStateWaiting => 'waiting to sync';

  @override
  String get mediaSynced => 'Synced';

  @override
  String get mediaSyncingEllipsis => 'Syncing…';

  @override
  String get mediaTabCast => 'Cast';

  @override
  String get mediaTabDetails => 'Details';

  @override
  String get mediaTabEpisodes => 'Episodes';

  @override
  String get mediaTabMoreLikeThis => 'More like this';

  @override
  String get mediaTabRelations => 'Relations';

  @override
  String get mediaTags => 'Tags';

  @override
  String mediaTalkingTo(String host, String reason) {
    return 'Talking to $host: $reason';
  }

  @override
  String get mediaTapPlusToAdd => 'Tap + to add one.';

  @override
  String mediaTapToMoveBetween(String modes) {
    return 'Tap to move between $modes.';
  }

  @override
  String get mediaTextColour => 'Text colour';

  @override
  String get mediaTheSchedule => 'the schedule';

  @override
  String mediaThisAndNext(int count) {
    return 'This one and the next $count';
  }

  @override
  String get mediaThisDevice => 'this device';

  @override
  String get mediaThisEpisode => 'This episode';

  @override
  String get mediaThisIsAnime => 'This is an anime';

  @override
  String get mediaThisRepository => 'this repository';

  @override
  String get mediaThisSource => 'this source';

  @override
  String get mediaThisSourceName => 'This source';

  @override
  String mediaTimeLeft(String time) {
    return '$time left';
  }

  @override
  String get mediaTimedOut => 'Timed out';

  @override
  String get mediaTiming => 'Timing';

  @override
  String mediaTitleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count titles',
      one: '1 title',
    );
    return '$_temp0';
  }

  @override
  String get mediaTitleNoTmdbId => 'This title has no TMDB id';

  @override
  String get mediaTmdbAddKey =>
      'This title has no TMDB id. Add your TMDB API key in Plugins so Yorin can look it up';

  @override
  String get mediaTmdbApiKey => 'TMDB API key';

  @override
  String get mediaTmdbFooter =>
      'Optional. Your own TMDB API key (v3) is passed to plugins and lets Yorin find titles that have no TMDB id. This product uses the TMDB API but is not endorsed or certified by TMDB.';

  @override
  String get mediaTmdbKeyPrompt =>
      'Paste your TMDB API key (v3). Leave it empty to remove it.';

  @override
  String get mediaTmdbRefusedKey => 'TMDB refused your API key';

  @override
  String get mediaTmdbUnknownTitle => 'TMDB doesn\'t know this title';

  @override
  String get mediaTmdbUnreachable =>
      'TMDB could not be reached to look up this title';

  @override
  String get mediaToggleSelection => 'Toggle selection';

  @override
  String mediaTomorrowAt(String time) {
    return 'Tomorrow $time';
  }

  @override
  String mediaTooBig(String size, String free) {
    return 'Too big · needs $size, $free free';
  }

  @override
  String get mediaTorBoxBadAnswer =>
      'TorBox answered something Yorin doesn\'t understand';

  @override
  String get mediaTorBoxBadKey => 'TorBox didn\'t accept your API key';

  @override
  String get mediaTorBoxBusy => 'TorBox is busy, try again in a minute';

  @override
  String get mediaTorBoxCached => 'TorBox, cached';

  @override
  String get mediaTorBoxConnected => 'TorBox connected';

  @override
  String get mediaTorBoxConnectedFooter =>
      'Torrents your add-ons return that TorBox has cached play from TorBox\'s servers as \"TB ⚡\" streams, before any peer-to-peer torrent.';

  @override
  String get mediaTorBoxDetail =>
      'A debrid service: cached torrents play as fast web streams';

  @override
  String mediaTorBoxHttp(int status) {
    return 'TorBox answered HTTP $status';
  }

  @override
  String get mediaTorBoxInvalidHash =>
      'This torrent stream has no valid info hash';

  @override
  String get mediaTorBoxNoVideo => 'TorBox has no video file for this stream';

  @override
  String get mediaTorBoxNotCached => 'No longer cached on TorBox';

  @override
  String get mediaTorBoxNotConnected =>
      'TorBox isn\'t connected. Add your API key in Settings › Watching › TorBox.';

  @override
  String get mediaTorBoxNotListed => 'This TorBox stream is no longer listed.';

  @override
  String get mediaTorBoxNotSetUp => 'TorBox not set up';

  @override
  String get mediaTorBoxPasteKey =>
      'Paste the API key from torbox.app › Settings.';

  @override
  String get mediaTorBoxPlan => 'Your TorBox plan doesn\'t include the API';

  @override
  String get mediaTorBoxSetupFooter =>
      'Paste your API key from torbox.app › Settings. TorBox streams the torrents your add-ons return from its own servers when it has them cached: fast, and no peer to peer. The key stays in secure storage and is only sent to TorBox.';

  @override
  String get mediaTorBoxUnreachable => 'Couldn\'t reach TorBox';

  @override
  String get mediaTorrentCouldNotStart => 'The torrent could not be started.';

  @override
  String get mediaTorrentFailed => 'The torrent failed';

  @override
  String get mediaTorrentFooter =>
      'Plays the torrent and magnet streams your Stremio add-ons already return, only when you pick one (no torrent search, never automatic, never downloads). Debrid and other web streams always come first. The first torrent you pick explains what P2P shares, your IP address included.';

  @override
  String get mediaTorrentFooterUnavailable =>
      'Torrent streaming isn\'t available in this build of Yorin, so no torrent can be started.';

  @override
  String get mediaTorrentNeedsOk => 'Torrent streaming needs your OK first.';

  @override
  String get mediaTorrentNeedsVpn =>
      'Needs a VPN: connect your VPN, or allow torrents without one in Settings › Watching › Torrent streaming.';

  @override
  String get mediaTorrentNoLongerListed => 'This torrent is no longer listed.';

  @override
  String get mediaTorrentNotAcknowledged =>
      'Read and accept how torrent streaming works first.';

  @override
  String get mediaTorrentOff =>
      'Torrent streaming is off. Turn it on in Settings › Watching › Torrent streaming.';

  @override
  String get mediaTorrentPointDownload =>
      'The video is downloaded from other people while you watch.';

  @override
  String get mediaTorrentPointLegal =>
      'Depending on where you live, this can get you notices from your internet provider or fines for copyrighted content.';

  @override
  String get mediaTorrentPointShareBold =>
      'your IP address is visible to everyone else in the swarm';

  @override
  String get mediaTorrentPointShareEnd => '.';

  @override
  String get mediaTorrentPointShareStart =>
      'BitTorrent shares pieces back, and ';

  @override
  String get mediaTorrentPointVpn =>
      'A debrid service or a VPN avoids that. To play torrents only while a VPN is connected, turn on Only with a VPN in Settings › Watching › Torrent streaming.';

  @override
  String get mediaTorrentStreaming => 'Torrent streaming';

  @override
  String get mediaTorrentStreamingDetail =>
      'Peer-to-peer streams from add-ons and plugins';

  @override
  String get mediaTorrentUnavailableBuild =>
      'Torrent streaming isn\'t available in this build of Yorin.';

  @override
  String mediaTorrentsConnectVpn(String line) {
    return '$line: connect a VPN to play them';
  }

  @override
  String mediaTorrentsHidden(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count torrent streams hidden',
      one: '1 torrent stream hidden',
    );
    return '$_temp0';
  }

  @override
  String get mediaTorrentsOff => 'Torrents off';

  @override
  String get mediaTorrentsOn => 'Torrents on';

  @override
  String mediaTorrentsUnavailableBuild(String line) {
    return '$line: torrent streaming isn\'t available in this build';
  }

  @override
  String get mediaTorrentsWithoutVpn => 'Torrents start without a VPN';

  @override
  String get mediaTrack => 'Track';

  @override
  String mediaTrackNumber(String id) {
    return 'Track $id';
  }

  @override
  String mediaTrackOn(String trackers) {
    return 'Track on $trackers?';
  }

  @override
  String get mediaTrackYourLibrary => 'Track your library';

  @override
  String get mediaTracked => 'Tracked';

  @override
  String mediaTrackerBadgeLabel(String tracker, String status) {
    return '$tracker: $status';
  }

  @override
  String mediaTrackerBadgeLabelFailed(String tracker, String status) {
    return '$tracker: $status, sync failed';
  }

  @override
  String mediaTrackerBusy(String tracker) {
    return '$tracker is busy (too many requests). Try again in a minute.';
  }

  @override
  String mediaTrackerCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count trackers',
      one: '1 tracker',
    );
    return '$_temp0';
  }

  @override
  String mediaTrackerCountNames(int count) {
    return '$count trackers';
  }

  @override
  String mediaTrackerDidNotUpdate(String tracker) {
    return '$tracker didn\'t update';
  }

  @override
  String get mediaTrackerFallback => 'Tracker';

  @override
  String mediaTrackerHasWatched(String tracker) {
    return '$tracker has it as watched';
  }

  @override
  String mediaTrackerIsAt(String tracker, String progress) {
    return '$tracker is at $progress';
  }

  @override
  String get mediaTrackerNoAnimeLists => 'This tracker has no anime lists.';

  @override
  String get mediaTrackerNoMovies =>
      'This tracker doesn\'t track movies and shows.';

  @override
  String mediaTrackerOffline(String host) {
    return 'You\'re offline or $host can\'t be reached.';
  }

  @override
  String mediaTrackerReturnedError(String tracker) {
    return '$tracker returned an error.';
  }

  @override
  String mediaTrackerReturnedHttp(String tracker, int status) {
    return '$tracker returned HTTP $status.';
  }

  @override
  String mediaTrackerReturnedHttpDetail(
    String tracker,
    int status,
    String detail,
  ) {
    return '$tracker returned HTTP $status: $detail';
  }

  @override
  String get mediaTrackerStatusBadge => 'Tracker status badge';

  @override
  String mediaTrackersUpdated(String trackers, String progress) {
    return '$trackers updated · $progress';
  }

  @override
  String mediaTrackersUpdatedEpisode(String trackers, int episode) {
    return '$trackers updated · Episode $episode';
  }

  @override
  String mediaTrackersUpdatedEpisodeCompleted(String trackers, int episode) {
    return '$trackers updated · Episode $episode · Completed';
  }

  @override
  String get mediaTracking => 'Tracking';

  @override
  String mediaTrackingOn(String trackers) {
    return 'Tracking on $trackers';
  }

  @override
  String mediaTracksAnimeNotMovies(String tracker) {
    return '$tracker tracks anime, not movies and shows.';
  }

  @override
  String mediaTracksMoviesNotAnime(String tracker) {
    return '$tracker tracks movies and shows, not anime.';
  }

  @override
  String mediaTracksWith(String trackers) {
    return 'Tracks with $trackers';
  }

  @override
  String get mediaTrailer => 'Trailer';

  @override
  String get mediaTrailersAndLinks => 'Trailers and links';

  @override
  String get mediaTraktCodeFooter =>
      'Allow access on Trakt, then copy the code it shows and paste it here.';

  @override
  String get mediaTraktNoCode => 'Trakt didn\'t return a login code.';

  @override
  String get mediaTraktNoToken => 'Trakt didn\'t return a login token.';

  @override
  String mediaTraktRefusedCode(int status) {
    return 'Trakt refused the login code (HTTP $status). Try again.';
  }

  @override
  String get mediaTraktRestartLogin =>
      'Start the Trakt login again: no login is waiting for a code.';

  @override
  String get mediaTryAgain => 'Try again';

  @override
  String get mediaTryAnotherFilter => 'Try another filter.';

  @override
  String get mediaTryAnotherTitle => 'Try another title.';

  @override
  String get mediaTryDifferentSearch => 'Try a different search.';

  @override
  String get mediaTryingAgain => 'Trying again…';

  @override
  String mediaTryingName(String name) {
    return 'Trying $name…';
  }

  @override
  String get mediaTurnOff => 'Turn off';

  @override
  String get mediaTurnedOffByRepo => 'Turned off by the repository';

  @override
  String get mediaTvTrackersFooter =>
      'Trakt and Simkl follow the movies and shows you watch: scrobbling, history, watchlist and ratings.';

  @override
  String get mediaTypeAll => 'All';

  @override
  String get mediaTypeMovies => 'Movies';

  @override
  String get mediaTypeTv => 'TV';

  @override
  String get mediaUndo => 'Undo';

  @override
  String mediaUndoneOn(String trackers) {
    return 'Undone on $trackers';
  }

  @override
  String get mediaUnlock => 'Unlock';

  @override
  String get mediaUnsupported => '(unsupported)';

  @override
  String mediaUnsupportedFormats(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'The $count streams found are MKV or another format that can\'t be saved for offline playback.',
      one: 'The stream found is MKV or another format that can\'t be saved for offline playback.',
    );
    return '$_temp0';
  }

  @override
  String get mediaUnverified => 'Unverified';

  @override
  String get mediaUnverifiedSource => 'Unverified source';

  @override
  String get mediaUnwatched => 'Unwatched';

  @override
  String get mediaUpNext => 'Up next';

  @override
  String mediaUpNextIn(int seconds) {
    return 'Up next in $seconds';
  }

  @override
  String get mediaUpdate => 'Update';

  @override
  String get mediaUpdateAlways => 'Always';

  @override
  String get mediaUpdateAsk => 'Ask';

  @override
  String get mediaUpdateCategory => 'Update category';

  @override
  String get mediaUpdateModeFooter =>
      'Always sends each watched episode to the trackers you are logged in to, Ask asks first, Never leaves them alone. Watching in incognito never updates.';

  @override
  String get mediaUpdateNever => 'Never';

  @override
  String mediaUpdateRepositories(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Update repositories',
      one: 'Update repository',
    );
    return '$_temp0';
  }

  @override
  String mediaUpdateToEpisode(String trackers, int episode) {
    return 'Update $trackers to episode $episode?';
  }

  @override
  String get mediaUpdateTrackersAfterWatching =>
      'Update trackers after watching';

  @override
  String mediaUpdateTrackersTo(String trackers, String progress) {
    return 'Update $trackers to $progress?';
  }

  @override
  String get mediaUpdates => 'Updates';

  @override
  String get mediaUpload => 'Upload';

  @override
  String get mediaUseForAllTitles => 'Use for all titles';

  @override
  String get mediaVersion => 'Version';

  @override
  String get mediaVoiceHeard => 'Voice heard';

  @override
  String get mediaVolumeBoost => 'Volume boost up to 200%';

  @override
  String mediaVolumePercent(int percent) {
    return 'Volume $percent%';
  }

  @override
  String get mediaVpnDetected => 'VPN detected';

  @override
  String mediaVpnDetectedInterface(String interface) {
    return 'VPN detected ($interface)';
  }

  @override
  String get mediaVpnFooter =>
      'The VPN check is best effort: it looks for a VPN tunnel (WireGuard, OpenVPN, IKEv2 and the usual VPN apps). If the VPN drops while a torrent plays, the torrent pauses. Upload is off unless you pick a cap, and stops with playback; the torrent\'s data is deleted as soon as the player closes. Older torrents\' data goes first when the cache is full.';

  @override
  String get mediaVpnLostPaused => 'VPN lost: paused';

  @override
  String get mediaWaitingForSimkl => 'Waiting for Simkl…';

  @override
  String get mediaWaitingToSyncRetry => 'Waiting to sync · Retry now';

  @override
  String get mediaWatch => 'Watch';

  @override
  String mediaWatchFromFooter(String title) {
    return 'Tap a source to play from it now. $title keeps it for every episode.';
  }

  @override
  String get mediaWatchFromPanelTitle => 'Watch from';

  @override
  String mediaWatchFromTitle(String episode) {
    return 'Watch $episode from';
  }

  @override
  String mediaWatchSourceFailed(String tried, String reason, String current) {
    return 'Couldn\'t switch to $tried ($reason). Still watching from $current.';
  }

  @override
  String mediaWatchSourceNotFound(String tried, String current) {
    return '$tried doesn\'t have this title. Still watching from $current.';
  }

  @override
  String get mediaWatched => 'Watched';

  @override
  String get mediaWatchedAgain => 'Watched again';

  @override
  String get mediaWatchedAt => 'Watched at';

  @override
  String mediaWatchedOfTotal(int watched, int total) {
    return '$watched/$total watched';
  }

  @override
  String mediaWatchingFrom(String source) {
    return 'Watching from: $source';
  }

  @override
  String get mediaWatchingFromLabel => 'Watching from';

  @override
  String get mediaWebView => 'WebView';

  @override
  String get mediaWeight => 'Weight';

  @override
  String get mediaWeightBold => 'Bold';

  @override
  String get mediaWeightHeavy => 'Heavy';

  @override
  String get mediaWeightMedium => 'Medium';

  @override
  String get mediaWeightRegular => 'Regular';

  @override
  String get mediaWeightSemibold => 'Semibold';

  @override
  String get mediaWeightShortRegular => 'Regu';

  @override
  String get mediaWeightShortSemibold => 'Semi';

  @override
  String get mediaWhenEpisodeOpens => 'When an episode opens';

  @override
  String get mediaWhereToWatch => 'Where to watch';

  @override
  String mediaWhereToWatchEpisode(String episode) {
    return 'Where to watch $episode';
  }

  @override
  String get mediaYourFile => 'Your file';

  @override
  String get mediaYourServersFolders => 'Your servers & folders';

  @override
  String get notifyActionCancelAll => 'Cancel all';

  @override
  String get notifyActionDelete => 'Delete';

  @override
  String get notifyActionDisableIncognito => 'Disable incognito mode';

  @override
  String get notifyActionDownload => 'Download';

  @override
  String get notifyActionMarkRead => 'Mark as read';

  @override
  String get notifyActionPause => 'Pause';

  @override
  String get notifyActionResume => 'Resume';

  @override
  String get notifyActionShare => 'Share';

  @override
  String get notifyActionViewChapters => 'View chapters';

  @override
  String get notifyBackupCreated => 'Backup created';

  @override
  String get notifyBackupCreating => 'Creating backup…';

  @override
  String get notifyBackupFailed => 'Backup failed';

  @override
  String get notifyBackupRestored => 'Restore complete';

  @override
  String get notifyBackupRestoring => 'Restoring backup…';

  @override
  String get notifyChannelBackupComplete => 'Backup and restore results';

  @override
  String get notifyChannelBackupCompleteInfo =>
      'When a backup or a restore finished or failed';

  @override
  String get notifyChannelBackupProgress => 'Backup and restore progress';

  @override
  String get notifyChannelBackupProgressInfo =>
      'Progress of a backup or a restore';

  @override
  String get notifyChannelDownloaderError => 'Download errors';

  @override
  String get notifyChannelDownloaderErrorInfo =>
      'Downloads that could not finish';

  @override
  String get notifyChannelDownloaderProgress => 'Download progress';

  @override
  String get notifyChannelDownloaderProgressInfo =>
      'Progress of running downloads, with pause and cancel';

  @override
  String get notifyChannelExtensions => 'Extension updates';

  @override
  String get notifyChannelExtensionsInfo => 'Updates for installed extensions';

  @override
  String get notifyChannelIncognito => 'Incognito mode';

  @override
  String get notifyChannelIncognitoInfo => 'Shown while incognito mode is on';

  @override
  String get notifyChannelLibraryErrors => 'Library update errors';

  @override
  String get notifyChannelLibraryErrorsInfo =>
      'Titles a library update could not refresh';

  @override
  String get notifyChannelLibraryProgress => 'Library update progress';

  @override
  String get notifyChannelLibraryProgressInfo =>
      'Progress of the running library update';

  @override
  String get notifyContentHiddenTitle => 'New chapters found';

  @override
  String notifyDownloadingPages(int done, int total) {
    return 'Downloading $done/$total';
  }

  @override
  String notifyDownloadingQueue(int count) {
    return 'Downloading ($count left)';
  }

  @override
  String get notifyDownloadsPaused => 'Downloads paused';

  @override
  String get notifyDownloadsPausedInfo => 'Resume them or cancel the queue';

  @override
  String notifyExtensionUpdatesBody(int count) {
    return '$count extensions can be updated';
  }

  @override
  String get notifyExtensionUpdatesTitle => 'Extension updates available';

  @override
  String get notifyHideContent => 'Hide notification content';

  @override
  String get notifyHideContentInfo =>
      'Show only generic texts in notifications';

  @override
  String get notifyIncognitoTitle => 'Incognito mode is on';

  @override
  String notifyLibraryErrors(int count) {
    return '$count titles could not be updated';
  }

  @override
  String get notifyRestoreFailed => 'Restore failed';

  @override
  String get notifyStorageFailedBody =>
      'Not enough free space, or some files could not be read. It tries again next time the app opens.';

  @override
  String get notifyStorageFailedTitle => 'Downloads not moved';

  @override
  String notifyStorageMovedBody(int count) {
    return '$count files are ready in the app. Your folder was not changed.';
  }

  @override
  String get notifyStorageMovedTitle => 'Downloads moved';

  @override
  String get notifyStorageMovingBody =>
      'Copying from your Yorin folder. Keep the app open if you can.';

  @override
  String get notifyStorageMovingTitle => 'Moving your downloads';

  @override
  String notifyUpdatingLibrary(String progress) {
    return 'Updating library… ($progress)';
  }

  @override
  String get novelsBooksAdd => 'Add';

  @override
  String get novelsBooksAddServer => 'Add a book server';

  @override
  String get novelsBooksAddServerButton => 'Add server';

  @override
  String get novelsBooksAddServerTitle => 'Add book server';

  @override
  String get novelsBooksAddToLibrary => 'Add to library';

  @override
  String get novelsBooksAniListUnexpected =>
      'AniList sent something unexpected.';

  @override
  String get novelsBooksApiKey => 'API key';

  @override
  String get novelsBooksBack => 'Back';

  @override
  String get novelsBooksCatalogs => 'Catalogs';

  @override
  String get novelsBooksCouldntLoad => 'Couldn\'t load';

  @override
  String novelsBooksDetailsFrom(String sources) {
    return 'Details from $sources. Yorin looks for a copy in your sources; it does not sell books.';
  }

  @override
  String novelsBooksDidntLoad(String message) {
    return 'Didn\'t load: $message';
  }

  @override
  String get novelsBooksDownloading => 'Downloading…';

  @override
  String novelsBooksDownloadingPercent(int percent) {
    return 'Downloading $percent%';
  }

  @override
  String get novelsBooksEdit => 'Edit';

  @override
  String get novelsBooksEditServer => 'Edit server';

  @override
  String novelsBooksErrorHttp(int code) {
    return 'The server answered with an error ($code).';
  }

  @override
  String get novelsBooksErrorNoSearch => 'This catalog has no search.';

  @override
  String get novelsBooksErrorNotCatalog =>
      'This address did not return an OPDS catalog.';

  @override
  String novelsBooksErrorNotWebAddress(String url) {
    return 'Not a web address: $url';
  }

  @override
  String get novelsBooksErrorOffline =>
      'You\'re offline. Connect to the internet or your network and try again.';

  @override
  String get novelsBooksErrorRedirects => 'Too many redirects.';

  @override
  String get novelsBooksErrorRequestFailed => 'The request failed.';

  @override
  String get novelsBooksErrorTimeout => 'The server took too long to answer.';

  @override
  String get novelsBooksErrorTooLarge => 'This file is too large to add.';

  @override
  String get novelsBooksErrorUnauthorized =>
      'The server refused these sign-in details.';

  @override
  String get novelsBooksErrorUnknown => 'Unknown error';

  @override
  String get novelsBooksErrorUnreachable =>
      'Can\'t reach the server. Check the address and that it is running.';

  @override
  String get novelsBooksFindCopy => 'Find a copy';

  @override
  String novelsBooksFrom(String catalog) {
    return 'From $catalog';
  }

  @override
  String get novelsBooksFromAniList => 'From AniList';

  @override
  String get novelsBooksFromOpenLibrary => 'From Open Library, today';

  @override
  String get novelsBooksGutenbergNoFile =>
      'Project Gutenberg has no downloadable file for this book.';

  @override
  String get novelsBooksGutenbergSubtitle => 'Free public-domain books';

  @override
  String get novelsBooksHelpCalibre =>
      'The address of your Calibre-Web. Yorin adds /opds.';

  @override
  String get novelsBooksHelpKavita =>
      'The address of your Kavita and the API key from your account\'s OPDS settings.';

  @override
  String get novelsBooksHelpKomga =>
      'The address of your Komga. Yorin adds /opds/v1.2/catalog.';

  @override
  String get novelsBooksHelpOther =>
      'The address of the catalog\'s start page.';

  @override
  String get novelsBooksHelpStandardEbooks =>
      'Standard Ebooks\' catalog is for Patrons Circle members: enter your e-mail.';

  @override
  String get novelsBooksImportFailed => 'Couldn\'t import';

  @override
  String get novelsBooksImportUnreadable => 'The file could not be read.';

  @override
  String get novelsBooksImporting => 'Importing…';

  @override
  String get novelsBooksInLibrary => 'In your library';

  @override
  String novelsBooksKeepSecret(String label) {
    return '$label (leave empty to keep it)';
  }

  @override
  String get novelsBooksKind => 'Kind';

  @override
  String novelsBooksLatestOn(String source) {
    return 'Latest on $source';
  }

  @override
  String get novelsBooksLightNovel => 'Light novel';

  @override
  String get novelsBooksListEmpty => 'This list is empty.';

  @override
  String get novelsBooksLookAgain => 'Look again';

  @override
  String get novelsBooksLooking => 'Looking…';

  @override
  String get novelsBooksMore => 'More';

  @override
  String get novelsBooksNameOptional => 'Name (optional)';

  @override
  String novelsBooksNeedsCheck(String place) {
    return '$place needs a quick check';
  }

  @override
  String get novelsBooksNoAppMessage =>
      'Install an app that reads this format, then try again.';

  @override
  String get novelsBooksNoAppTitle => 'No app can open this file';

  @override
  String get novelsBooksNoCatalogue => 'No book catalogue';

  @override
  String get novelsBooksNoCopyFound =>
      'No copy found. Add a book server or install a source, then try again.';

  @override
  String get novelsBooksNoCopyHere => 'No copy here';

  @override
  String get novelsBooksNoEpubPdf => 'There is no EPUB or PDF to download.';

  @override
  String get novelsBooksNoEpubPdfShort => 'No EPUB or PDF to download';

  @override
  String get novelsBooksNoFile => 'This book has no file to add.';

  @override
  String novelsBooksNoMatch(String query) {
    return 'No book matches \"$query\".';
  }

  @override
  String get novelsBooksNoResults => 'No results';

  @override
  String get novelsBooksNotOpds =>
      'That address is not an OPDS catalog. Check the address and the kind of server.';

  @override
  String get novelsBooksNothingHere => 'Nothing here';

  @override
  String get novelsBooksNovelOpenFailed => 'This novel could not be opened.';

  @override
  String get novelsBooksOffline => 'You\'re offline';

  @override
  String get novelsBooksOpen => 'Open';

  @override
  String get novelsBooksOpenInBrowser => 'Open in browser';

  @override
  String get novelsBooksPassCheck => 'Pass the check';

  @override
  String get novelsBooksPassword => 'Password';

  @override
  String get novelsBooksPatronsEmail => 'Patrons Circle e-mail';

  @override
  String get novelsBooksPopularGutenberg => 'Popular on Project Gutenberg';

  @override
  String novelsBooksPopularOn(String source) {
    return 'Popular on $source';
  }

  @override
  String get novelsBooksPresetOther => 'Other';

  @override
  String novelsBooksRefused(String place) {
    return '$place refused the request';
  }

  @override
  String get novelsBooksRefusedDetails =>
      'The server refused these details. Check the username and password (or the API key).';

  @override
  String get novelsBooksRemove => 'Remove';

  @override
  String get novelsBooksRemoveServer => 'Remove server';

  @override
  String get novelsBooksSearch => 'Search books';

  @override
  String get novelsBooksServerNoSearch => 'This server has no search.';

  @override
  String get novelsBooksServerPrivacy =>
      'Yorin talks only to this server. The password stays in the secure storage, not in a backup.';

  @override
  String get novelsBooksServerRemoved => 'Server removed';

  @override
  String get novelsBooksServerRemovedError => 'This server was removed.';

  @override
  String get novelsBooksServerTitle => 'Book server';

  @override
  String get novelsBooksServers => 'Book servers';

  @override
  String get novelsBooksServersFooter =>
      'Calibre-Web, Kavita, Komga, Standard Ebooks and other OPDS catalogs.';

  @override
  String get novelsBooksSheetTitle => 'Book';

  @override
  String novelsBooksShelfFailed(String title) {
    return '$title didn\'t load. Tap to retry.';
  }

  @override
  String get novelsBooksSignInNeeded => 'Sign-in needed';

  @override
  String get novelsBooksTheCatalogues => 'the book catalogues';

  @override
  String get novelsBooksTrendingBooks => 'Trending books';

  @override
  String get novelsBooksTrendingLightNovels => 'Trending light novels';

  @override
  String get novelsBooksTryAgain => 'Try again';

  @override
  String get novelsBooksUsername => 'Username';

  @override
  String novelsBrowseAddedRepo(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Added $name: $count plugins.',
      one: 'Added $name: 1 plugin.',
    );
    return '$_temp0';
  }

  @override
  String get novelsBrowseApply => 'Apply';

  @override
  String get novelsBrowseBookSources => 'Book sources';

  @override
  String novelsBrowseChangedOnDisk(String name, String where) {
    return '$name changed on disk. Reinstall it in $where.';
  }

  @override
  String get novelsBrowseExcluded => 'Excluded';

  @override
  String get novelsBrowseExtensions => 'Extensions';

  @override
  String get novelsBrowseFilters => 'Filters';

  @override
  String novelsBrowseFiltersActive(int count) {
    return '$count active';
  }

  @override
  String get novelsBrowseImportBook => 'Import an EPUB or PDF';

  @override
  String get novelsBrowseIncluded => 'Included';

  @override
  String get novelsBrowseLatest => 'Latest';

  @override
  String get novelsBrowseListEmpty => 'This list is empty.';

  @override
  String get novelsBrowseManageSources => 'Manage sources';

  @override
  String get novelsBrowseMore => 'More';

  @override
  String get novelsBrowseNeedsAttention => 'Needs attention';

  @override
  String get novelsBrowseNoPlugins => 'No plugins installed';

  @override
  String get novelsBrowseNoSources => 'No sources yet';

  @override
  String get novelsBrowseNoSourcesMessage =>
      'Add a plugin repository to browse web novels, or import an EPUB or PDF from Files.';

  @override
  String get novelsBrowseNotALink => 'That is not a link.';

  @override
  String get novelsBrowseNothingHere => 'Nothing here';

  @override
  String novelsBrowsePluginsInstalled(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count plugins installed',
      one: '1 plugin installed',
    );
    return '$_temp0';
  }

  @override
  String get novelsBrowsePopular => 'Popular';

  @override
  String get novelsBrowseReset => 'Reset';

  @override
  String get novelsBrowseSearch => 'Search';

  @override
  String get novelsBrowseSearchSource => 'Search this source';

  @override
  String get novelsBrowseSettings => 'Settings';

  @override
  String get novelsBrowseSettingsSources => 'Settings › Sources';

  @override
  String get novelsBrowseSources => 'Sources';

  @override
  String get novelsBrowseTypeTitle => 'Type a title and press Search.';

  @override
  String novelsDetailAbout(String duration) {
    return 'about $duration';
  }

  @override
  String get novelsDetailAboutHeader => 'About';

  @override
  String get novelsDetailAdd => 'Add';

  @override
  String get novelsDetailAddToLibrary => 'Add to library';

  @override
  String get novelsDetailBookmark => 'Bookmark';

  @override
  String get novelsDetailBookmarks => 'Bookmarks';

  @override
  String novelsDetailCantRead(String format) {
    return 'Yorin can\'t read $format files yet. Open it in another app.';
  }

  @override
  String get novelsDetailCategories => 'Categories';

  @override
  String get novelsDetailCategoryName => 'Name';

  @override
  String get novelsDetailChangeMatch => 'Change match…';

  @override
  String novelsDetailChapterCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
      one: '1 chapter',
    );
    return '$_temp0';
  }

  @override
  String novelsDetailChapterNumber(String number) {
    return 'Chapter $number';
  }

  @override
  String novelsDetailChapterOfTotal(int index, int total) {
    return 'chapter $index of $total';
  }

  @override
  String get novelsDetailContents => 'Contents';

  @override
  String novelsDetailContinue(String chapter) {
    return 'Continue · $chapter';
  }

  @override
  String get novelsDetailCopyTitle => 'Copy title';

  @override
  String get novelsDetailCurrent => 'Current';

  @override
  String get novelsDetailCustomizePage => 'Customize page…';

  @override
  String get novelsDetailDownload => 'Download';

  @override
  String get novelsDetailDownloadAllUnread => 'Download all unread';

  @override
  String get novelsDetailDownloadAndRead => 'Download & read';

  @override
  String get novelsDetailDownloadBook => 'Download book';

  @override
  String get novelsDetailDownloadFailed => 'Couldn\'t download';

  @override
  String get novelsDetailDownloadNext5 => 'Download next 5 unread';

  @override
  String get novelsDetailEditCategories => 'Edit categories';

  @override
  String get novelsDetailFileGone =>
      'This book\'s file isn\'t on this device any more. Import it again to read it.';

  @override
  String get novelsDetailFileMissing => 'File missing';

  @override
  String get novelsDetailFilterAll => 'All';

  @override
  String get novelsDetailFilterDownloaded => 'Downloaded';

  @override
  String get novelsDetailFindDetails => 'Find details…';

  @override
  String get novelsDetailHighlights => 'Highlights';

  @override
  String get novelsDetailInLibrary => 'In library';

  @override
  String get novelsDetailJumpToCurrent => 'Jump to the current chapter';

  @override
  String get novelsDetailKind => 'Kind';

  @override
  String get novelsDetailLastRead => 'Last read';

  @override
  String novelsDetailLibraryLabel(String state) {
    return 'Library, $state';
  }

  @override
  String get novelsDetailLoading => 'Loading';

  @override
  String get novelsDetailMarkAllRead => 'Mark all as read';

  @override
  String get novelsDetailMarkAllUnread => 'Mark all as unread';

  @override
  String get novelsDetailMarkRead => 'Mark as read';

  @override
  String get novelsDetailMarkUnread => 'Mark as unread';

  @override
  String novelsDetailMinutesPerChapterShort(int minutes) {
    return '~$minutes min/ch';
  }

  @override
  String get novelsDetailMore => 'More';

  @override
  String get novelsDetailNewCategory => 'New category';

  @override
  String get novelsDetailNewCategoryEllipsis => 'New category…';

  @override
  String get novelsDetailNewestFirst => 'Newest first';

  @override
  String get novelsDetailNewestFirstLower => 'newest first';

  @override
  String get novelsDetailNoChapters => 'No chapters';

  @override
  String get novelsDetailNoChaptersYet => 'This novel has no chapters yet.';

  @override
  String get novelsDetailNoContents => 'No contents in this book';

  @override
  String get novelsDetailNoMatch => 'No chapters match.';

  @override
  String get novelsDetailNoneDownloaded => 'No chapters are downloaded.';

  @override
  String get novelsDetailNotFound => 'Novel not found';

  @override
  String get novelsDetailOfflineContents => 'Offline: downloaded chapters';

  @override
  String get novelsDetailOldestFirst => 'Oldest first';

  @override
  String get novelsDetailOldestFirstLower => 'oldest first';

  @override
  String get novelsDetailOpenInAnotherApp => 'Open in another app';

  @override
  String get novelsDetailOpenInWebView => 'Open in WebView';

  @override
  String get novelsDetailOpenInWebViewLower => 'Open in web view';

  @override
  String get novelsDetailOpenPageInWebView =>
      'Open the novel\'s page in a web view';

  @override
  String novelsDetailPages(int count) {
    return '$count pages';
  }

  @override
  String get novelsDetailPassCheck => 'Pass the check';

  @override
  String get novelsDetailRead => 'Read';

  @override
  String get novelsDetailReadAgain => 'Read again';

  @override
  String novelsDetailReadOfTotal(int read, int total) {
    return '$read of $total';
  }

  @override
  String get novelsDetailRefresh => 'Refresh';

  @override
  String get novelsDetailRemoveDownload => 'Remove download';

  @override
  String get novelsDetailRemoveDownloads => 'Remove downloads';

  @override
  String get novelsDetailRemoveFromLibrary => 'Remove from library';

  @override
  String get novelsDetailSearchContents => 'Search contents';

  @override
  String get novelsDetailSearchElsewhere => 'Search elsewhere';

  @override
  String novelsDetailSearchFor(String author) {
    return 'Search for $author';
  }

  @override
  String novelsDetailSectionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sections',
      one: '1 section',
    );
    return '$_temp0';
  }

  @override
  String get novelsDetailShare => 'Share';

  @override
  String get novelsDetailShareLink => 'Share the novel\'s link';

  @override
  String novelsDetailSortFilter(String order) {
    return 'Sort and filter, $order';
  }

  @override
  String get novelsDetailSource => 'Source';

  @override
  String get novelsDetailStartReading => 'Start reading';

  @override
  String novelsDetailStatChapters(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'chapters',
      one: 'chapter',
    );
    return '$_temp0';
  }

  @override
  String novelsDetailStatMinutes(int minutes) {
    return '~$minutes min';
  }

  @override
  String get novelsDetailStatPerChapter => 'per chapter';

  @override
  String get novelsDetailStatRating => 'rating';

  @override
  String get novelsDetailStatYear => 'year';

  @override
  String get novelsDetailStoredOnDevice => 'Stored on this device.';

  @override
  String get novelsDetailTracked => 'Tracked';

  @override
  String novelsDetailTrackedOn(String trackers) {
    return 'Tracked on $trackers';
  }

  @override
  String get novelsDetailTracking => 'Tracking';

  @override
  String get novelsDetailUnbookmark => 'Unbookmark';

  @override
  String get novelsDetailUnlinkDetails => 'Unlink details';

  @override
  String get novelsDetailUnread => 'Unread';

  @override
  String get novelsDetailWebView => 'WebView';

  @override
  String get novelsDetailYourReading => 'Your reading';

  @override
  String get novelsDetailsChangeMatch => 'Change match';

  @override
  String get novelsDetailsCurrent => 'Current';

  @override
  String novelsDetailsDidNotAnswer(String catalogs) {
    return '$catalogs did not answer. Showing the rest.';
  }

  @override
  String get novelsDetailsFind => 'Find details';

  @override
  String get novelsDetailsGone => 'The catalog has no such entry any more.';

  @override
  String get novelsDetailsHeader => 'Details';

  @override
  String novelsDetailsListAnd(String first, String second) {
    return '$first and $second';
  }

  @override
  String get novelsDetailsLoadFailed => 'Details couldn\'t be loaded.';

  @override
  String novelsDetailsMatchedAuto(String title) {
    return 'Matched automatically: $title';
  }

  @override
  String get novelsDetailsNoCatalogAnswered =>
      'No catalog answered. Check your connection.';

  @override
  String get novelsDetailsNoResults => 'No results';

  @override
  String get novelsDetailsNone => 'No details from catalogs yet.';

  @override
  String get novelsDetailsSearchPlaceholder => 'Title or author';

  @override
  String get novelsDetailsUnlinked => 'Details are unlinked.';

  @override
  String get novelsDetailsUseThis => 'Use this';

  @override
  String novelsDetailsYourMatch(String title) {
    return 'Your match: $title';
  }

  @override
  String get novelsErrorCouldntLoad => 'Couldn\'t load';

  @override
  String get novelsErrorOpenInWebView => 'Open in web view';

  @override
  String get novelsFileArchive => 'The file is an archive that is not a book.';

  @override
  String get novelsFileCancelled => 'The download was cancelled.';

  @override
  String get novelsFileChallenge =>
      'The source is showing a browser check. Open its site in WebView to pass it, then try again.';

  @override
  String get novelsFileChecking => 'Checking the site…';

  @override
  String get novelsFileConfirming => 'Confirm the check in the browser window';

  @override
  String novelsFileHttp(String status) {
    return 'The source answered $status for the file.';
  }

  @override
  String get novelsFileReasonNotWeb => 'not a web address';

  @override
  String get novelsFileReasonRedirects => 'too many redirects';

  @override
  String novelsFileRefused(String reason) {
    return 'The file address is not allowed: $reason.';
  }

  @override
  String get novelsFileRestarting => 'Retrying the download…';

  @override
  String get novelsFileTooLarge => 'The file is larger than 500 MB.';

  @override
  String get novelsFileUnknownFormat => 'Unknown file type.';

  @override
  String novelsFileWebPage(String host, String status) {
    return 'The site sent a web page instead of the book ($host, HTTP $status). It may be a waiting page, a sign-in or a check: open the novel\'s page in the browser and try again.';
  }

  @override
  String get novelsFilesAdded => 'Added to your library';

  @override
  String get novelsFilesAdding => 'Adding to your library…';

  @override
  String get novelsFilesDownload => 'Download';

  @override
  String get novelsFilesDownloadFailed => 'The download failed.';

  @override
  String get novelsFilesLoadFailed => 'Couldn\'t load the files';

  @override
  String get novelsFilesNone => 'No book files';

  @override
  String get novelsFilesNoneMessage =>
      'This source has no book files for this novel.';

  @override
  String get novelsFilesOpen => 'Open';

  @override
  String get novelsFilesOpenCheck => 'Open check';

  @override
  String novelsFilesProgress(String received, String total) {
    return '$received of $total';
  }

  @override
  String get novelsFilesTitle => 'Book files';

  @override
  String get novelsFilesTryAgain => 'Try again';

  @override
  String get novelsKindBook => 'Book';

  @override
  String get novelsKindLightNovel => 'Light novel';

  @override
  String get novelsKindWebNovel => 'Web novel';

  @override
  String get novelsLibraryAddPluginRepo => 'Add a plugin repo';

  @override
  String novelsLibraryChapterBadge(int read, int total) {
    return 'Ch. $read/$total';
  }

  @override
  String get novelsLibraryClearFilters => 'Clear filters';

  @override
  String get novelsLibraryDownloaded => 'Downloaded';

  @override
  String get novelsLibraryEmptyMessage => 'Add a plugin repo or import a book.';

  @override
  String get novelsLibraryEmptyTitle => 'No novels yet';

  @override
  String get novelsLibraryImportBook => 'Import a book';

  @override
  String get novelsLibraryImportFromTrackers => 'Import from trackers';

  @override
  String get novelsLibraryManageSources => 'Manage sources';

  @override
  String get novelsLibraryNoMatches => 'No matches';

  @override
  String get novelsLibraryNoMatchesMessage => 'No novel fits these filters.';

  @override
  String get novelsLibraryOptions => 'Library options';

  @override
  String novelsLibraryPercentRead(String percent) {
    return '$percent percent read';
  }

  @override
  String get novelsLibraryRemove => 'Remove from library';

  @override
  String get novelsLibrarySearch => 'Search novels';

  @override
  String get novelsLibrarySortDateAdded => 'Date added';

  @override
  String get novelsLibrarySortLastRead => 'Last read';

  @override
  String get novelsLibrarySortTitle => 'Title';

  @override
  String get novelsLibrarySortUnread => 'Unread chapters';

  @override
  String get novelsLibrarySurpriseMe => 'Surprise me';

  @override
  String get novelsLibraryUnread => 'Unread';

  @override
  String novelsLibraryUnreadChapters(int count) {
    return '$count unread chapters';
  }

  @override
  String get novelsLibraryUpdateCategory => 'Update category';

  @override
  String get novelsLibraryUpdateLibrary => 'Update library';

  @override
  String novelsLibraryUpdating(int done, int total, String title) {
    return 'Updating $done of $total · $title';
  }

  @override
  String get novelsLoading => 'Loading';

  @override
  String get novelsModeContinuous => 'Continuous';

  @override
  String get novelsModeContinuousExplanation =>
      'Chapters follow each other as you scroll, like the manga long strip.';

  @override
  String get novelsModePaged => 'Paged';

  @override
  String get novelsModePagedExplanation =>
      'One page at a time. Tap the sides or swipe to turn.';

  @override
  String get novelsModeScroll => 'Scroll';

  @override
  String get novelsModeScrollExplanation =>
      'The chapter scrolls. At its end, the next one opens.';

  @override
  String get novelsPdfBrightness => 'Brightness';

  @override
  String get novelsPdfContents => 'Contents';

  @override
  String get novelsPdfContentsAndPages => 'Contents and pages';

  @override
  String get novelsPdfCropMargins => 'Crop margins';

  @override
  String get novelsPdfDisplay => 'Display';

  @override
  String get novelsPdfFirstPageAlone => 'First page alone';

  @override
  String get novelsPdfFitPage => 'Fit page';

  @override
  String get novelsPdfFitPageOption => 'Page';

  @override
  String get novelsPdfFitWidth => 'Fit width';

  @override
  String get novelsPdfFitWidthOption => 'Width';

  @override
  String get novelsPdfNextPage => 'Next page';

  @override
  String get novelsPdfNoContents => 'No contents';

  @override
  String get novelsPdfNoMatches => 'No matches';

  @override
  String get novelsPdfNoOutline =>
      'This PDF has no outline. Use Pages to browse it.';

  @override
  String get novelsPdfOpenFailed => 'Couldn\'t open this book';

  @override
  String get novelsPdfPages => 'Pages';

  @override
  String get novelsPdfPreviousPage => 'Previous page';

  @override
  String get novelsPdfThisBook => 'This book';

  @override
  String get novelsPdfThisBookFooter =>
      'Fit and zoom are remembered for this book.';

  @override
  String get novelsPdfTwoPages => 'Two pages';

  @override
  String novelsPdfZoom(int percent) {
    return 'Zoom $percent%';
  }

  @override
  String get novelsPdfZoomIn => 'Zoom in';

  @override
  String get novelsPdfZoomOption => 'Zoom';

  @override
  String get novelsPdfZoomOut => 'Zoom out';

  @override
  String get novelsPluginBookFiles => 'Book files';

  @override
  String get novelsPluginBrowse => 'Browse';

  @override
  String get novelsPluginCatalogFirst => 'Catalog first';

  @override
  String get novelsPluginCatalogFirstFooter =>
      'Look each novel up in Open Library, Google Books or AniList and show that cover when it finds a good match, else the site\'s. Kept on this device only.';

  @override
  String get novelsPluginClearCookies => 'Clear cookies';

  @override
  String get novelsPluginClearCookiesMessage =>
      'You may be asked to pass the site\'s check again.';

  @override
  String get novelsPluginClearCookiesRow => 'Clear cookies for this site';

  @override
  String get novelsPluginClearCookiesTitle => 'Clear cookies for this site?';

  @override
  String get novelsPluginConfirmHuman =>
      'The site asked to confirm you\'re human';

  @override
  String get novelsPluginCookiesCleared => 'Cookies cleared';

  @override
  String get novelsPluginCovers => 'Covers';

  @override
  String novelsPluginLoadThroughBrowser(String host) {
    return 'Load $host through browser';
  }

  @override
  String get novelsPluginLoadThroughBrowserFooter =>
      'Load through browser is for sites whose check only works in a browser: requests run inside a hidden web view. Turn it off to load directly again.';

  @override
  String get novelsPluginLoadedNormally => 'The site loaded normally last time';

  @override
  String get novelsPluginMultiLanguage => 'Multi-language';

  @override
  String get novelsPluginNeedsCheck => 'Needs a check';

  @override
  String get novelsPluginNoCheckNeeded => 'No check needed';

  @override
  String get novelsPluginOpen => 'Open';

  @override
  String get novelsPluginOpenInWebView => 'Open site in WebView';

  @override
  String get novelsPluginResetDefaults => 'Reset to defaults';

  @override
  String get novelsPluginSettings => 'Plugin settings';

  @override
  String get novelsPluginSettingsFooter =>
      'These come from the plugin. The source reloads after you change one.';

  @override
  String get novelsPluginShowInBrowse => 'Show in Browse';

  @override
  String get novelsPluginSiteAccess => 'Site access';

  @override
  String get novelsPluginSourceFirst => 'Source first';

  @override
  String get novelsPluginSourceFirstFooter =>
      'Use the site\'s covers, and fall back to Open Library, Google Books or AniList when one is missing or slow.';

  @override
  String get novelsPluginUninstall => 'Uninstall';

  @override
  String get novelsPluginUninstallMessage =>
      'Novels already in your library stay, and read again once the plugin is back.';

  @override
  String novelsPluginUninstallTitle(String name) {
    return 'Uninstall $name?';
  }

  @override
  String novelsPluginUpdateTo(String version) {
    return 'Update to $version';
  }

  @override
  String get novelsPluginWebNovels => 'Web novels';

  @override
  String get novelsReaderAddBookmark => 'Add bookmark';

  @override
  String get novelsReaderAllSettings => 'All reader settings';

  @override
  String get novelsReaderAutoScroll => 'Auto-scroll';

  @override
  String novelsReaderAutoScrollNote(String speed) {
    return '$speed. It pauses while you touch the page and stops at the end of the book.';
  }

  @override
  String get novelsReaderAutoScrollSpeed => 'Auto-scroll speed';

  @override
  String get novelsReaderBack => 'Back';

  @override
  String get novelsReaderBackToBook => 'Back to the book';

  @override
  String get novelsReaderBattery => 'Battery';

  @override
  String novelsReaderBatteryPercent(int percent) {
    return 'Battery $percent percent';
  }

  @override
  String get novelsReaderBookDetails => 'Book details';

  @override
  String get novelsReaderBookFileMissing =>
      'The book\'s file is not on this device. Add it again from its server or import it again.';

  @override
  String get novelsReaderBookmarkAdded => 'Bookmark added';

  @override
  String get novelsReaderBookmarks => 'Bookmarks';

  @override
  String get novelsReaderBookmarksHighlights => 'Bookmarks and highlights';

  @override
  String get novelsReaderChapterMissing => 'This chapter is missing.';

  @override
  String novelsReaderChapterShort(String number) {
    return 'Ch. $number';
  }

  @override
  String get novelsReaderCloseSearch => 'Close search';

  @override
  String get novelsReaderContents => 'Contents';

  @override
  String get novelsReaderCustomColours => 'Custom colours';

  @override
  String get novelsReaderDim => 'Dim';

  @override
  String get novelsReaderDownloadMoreToSearch =>
      'Download more to search them too.';

  @override
  String get novelsReaderFollowSystem => 'Follow the system appearance';

  @override
  String get novelsReaderFont => 'Font';

  @override
  String get novelsReaderFontSans => 'Sans';

  @override
  String get novelsReaderFontSerif => 'Serif';

  @override
  String novelsReaderHighlightLabel(String colour, String text) {
    String _temp0 = intl.Intl.selectLogic(colour, {
      'yellow': 'yellow',
      'green': 'green',
      'blue': 'blue',
      'pink': 'pink',
      'other': '$colour',
    });
    return '$_temp0 highlight, $text';
  }

  @override
  String get novelsReaderHighlights => 'Highlights';

  @override
  String get novelsReaderJustify => 'Justify text';

  @override
  String get novelsReaderKeepScreenOn => 'Keep screen on';

  @override
  String get novelsReaderLargerText => 'Larger text';

  @override
  String get novelsReaderLineSpacing => 'Line spacing';

  @override
  String get novelsReaderLoadingChapter => 'Loading chapter';

  @override
  String get novelsReaderLoadingChapterEllipsis => 'Loading chapter…';

  @override
  String get novelsReaderLoadingNext => 'Loading the next chapter…';

  @override
  String get novelsReaderMargins => 'Margins';

  @override
  String get novelsReaderMarkFinished => 'Mark finished';

  @override
  String get novelsReaderMarkedFinished => 'Marked as finished';

  @override
  String novelsReaderMatchOf(int index, int total) {
    return '$index of $total';
  }

  @override
  String novelsReaderMinLeft(int minutes) {
    return '$minutes min left';
  }

  @override
  String get novelsReaderMode => 'Mode';

  @override
  String get novelsReaderMore => 'More';

  @override
  String get novelsReaderNextChapter => 'Next chapter';

  @override
  String get novelsReaderNextMatch => 'Next match';

  @override
  String get novelsReaderNextSentence => 'Next sentence';

  @override
  String get novelsReaderNoBookmarks => 'No bookmarks yet.';

  @override
  String get novelsReaderNoBookmarksDetail =>
      'Tap the bookmark button in the reader to save your place.';

  @override
  String get novelsReaderNoChaptersMatch => 'No chapters match.';

  @override
  String get novelsReaderNoContents => 'No contents in this book';

  @override
  String get novelsReaderNoHighlights => 'No highlights yet.';

  @override
  String get novelsReaderNoHighlightsDetail =>
      'Select text in the reader to highlight it or add a note.';

  @override
  String get novelsReaderNoMatchesHere => 'No matches here';

  @override
  String get novelsReaderNoMatchesSearched =>
      'No matches in the searched chapters.';

  @override
  String novelsReaderOfThisChapter(String percent) {
    return '$percent of this chapter';
  }

  @override
  String get novelsReaderOpenChapterFailed => 'Couldn\'t open this chapter';

  @override
  String get novelsReaderOpenInBrowser => 'Open in browser';

  @override
  String get novelsReaderOpenInSafari => 'Open in Safari';

  @override
  String get novelsReaderOpenInWebView => 'Open in web view';

  @override
  String get novelsReaderOpenLinkBrowser => 'Open this link in the browser?';

  @override
  String get novelsReaderOpenLinkSafari => 'Open this link in Safari?';

  @override
  String novelsReaderPageOf(int page, int pages) {
    return 'Page $page of $pages';
  }

  @override
  String novelsReaderPageShort(int page) {
    return 'p. $page';
  }

  @override
  String get novelsReaderPauseAutoScroll => 'Pause auto-scroll';

  @override
  String get novelsReaderPauseReadingAloud => 'Pause reading aloud';

  @override
  String get novelsReaderPdfFailed => 'This PDF could not be opened.';

  @override
  String novelsReaderPercent(int percent) {
    return '$percent percent';
  }

  @override
  String get novelsReaderPositionInBook => 'Position in the book';

  @override
  String get novelsReaderPositionInChapter => 'Position in chapter';

  @override
  String get novelsReaderPreviousChapter => 'Previous chapter';

  @override
  String get novelsReaderPreviousMatch => 'Previous match';

  @override
  String get novelsReaderPreviousSentence => 'Previous sentence';

  @override
  String get novelsReaderProgressInChapter => 'Progress in the chapter';

  @override
  String get novelsReaderQuickSettings => 'Quick settings';

  @override
  String get novelsReaderRate => 'Rate';

  @override
  String novelsReaderRateTimes(String rate) {
    return '$rate times';
  }

  @override
  String get novelsReaderReachedEnd => 'You reached the end';

  @override
  String get novelsReaderReadAgain => 'Read again';

  @override
  String get novelsReaderReadAloud => 'Read aloud';

  @override
  String get novelsReaderReadingAloud => 'Reading aloud';

  @override
  String get novelsReaderReadingAloudEllipsis => 'Reading aloud…';

  @override
  String novelsReaderReadingAloudVoice(String voice) {
    return 'Reading aloud · $voice';
  }

  @override
  String get novelsReaderReadingMode => 'Reading mode';

  @override
  String get novelsReaderRemoveBookmark => 'Remove bookmark';

  @override
  String get novelsReaderResumeReadingAloud => 'Resume reading aloud';

  @override
  String get novelsReaderSearch => 'Search';

  @override
  String get novelsReaderSearchContents => 'Search contents';

  @override
  String novelsReaderSearchFailed(int count) {
    return '$count chapters couldn\'t be read.';
  }

  @override
  String get novelsReaderSearchInBook => 'Search in the book';

  @override
  String novelsReaderSearchMinChars(int count) {
    return 'Type at least $count characters.';
  }

  @override
  String get novelsReaderSearchResults => 'Search results';

  @override
  String novelsReaderSearchingBook(String title) {
    return 'Searching every chapter of $title.';
  }

  @override
  String novelsReaderSearchingDownloaded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Searching the $count downloaded chapters and the open one.',
      one: 'Searching the 1 downloaded chapter and the open one.',
    );
    return '$_temp0';
  }

  @override
  String novelsReaderSearchingProgress(int done, int total) {
    return 'Searching $done of $total chapters…';
  }

  @override
  String get novelsReaderSettings => 'Settings';

  @override
  String get novelsReaderSleepTimer => 'Sleep timer';

  @override
  String get novelsReaderSmallerText => 'Smaller text';

  @override
  String get novelsReaderSpeed => 'Speed';

  @override
  String get novelsReaderSpeedAndVoice => 'Speed and voice';

  @override
  String get novelsReaderStartAutoScroll => 'Start auto-scroll';

  @override
  String get novelsReaderStopReadingAloud => 'Stop reading aloud';

  @override
  String get novelsReaderSystemDefault => 'System default';

  @override
  String get novelsReaderTabColours => 'Colours';

  @override
  String get novelsReaderTabReading => 'Reading';

  @override
  String get novelsReaderTabText => 'Text';

  @override
  String get novelsReaderTextAndPage => 'Text and page';

  @override
  String get novelsReaderTextSize => 'Text size';

  @override
  String get novelsReaderTheBook => 'the book';

  @override
  String get novelsReaderTheme => 'Theme';

  @override
  String get novelsReaderUnderOneMinLeft => 'Under 1 min left';

  @override
  String get novelsReaderVoice => 'Voice';

  @override
  String novelsReaderYouFinished(String title) {
    return 'You finished $title';
  }

  @override
  String get novelsRowBookmarked => 'bookmarked';

  @override
  String get novelsRowCurrent => 'current';

  @override
  String get novelsRowDownloaded => 'downloaded';

  @override
  String get novelsRowInProgress => 'in progress';

  @override
  String novelsRowPercent(String percent) {
    return '$percent percent';
  }

  @override
  String get novelsRowRead => 'read';

  @override
  String get novelsSettingsAlignJustified => 'Justified';

  @override
  String get novelsSettingsAlignLeft => 'Left';

  @override
  String get novelsSettingsAlignment => 'Alignment';

  @override
  String get novelsSettingsApply => 'Apply';

  @override
  String novelsSettingsApplyProfile(String name) {
    return 'Apply profile $name';
  }

  @override
  String get novelsSettingsAuto => 'Auto';

  @override
  String get novelsSettingsAutoScroll => 'Auto-scroll';

  @override
  String get novelsSettingsAutoScrollFooter =>
      'Start it from the reader\'s bar. Paged mode turns the page every few seconds; speed 0 is off.';

  @override
  String get novelsSettingsAutoScrollSpeed => 'Auto-scroll speed';

  @override
  String get novelsSettingsBackground => 'Background';

  @override
  String get novelsSettingsBattery => 'Battery';

  @override
  String get novelsSettingsBookTitle => 'Book title';

  @override
  String get novelsSettingsCentre => 'Centre';

  @override
  String get novelsSettingsChapterTitle => 'Chapter title';

  @override
  String get novelsSettingsChapterTitleBar => 'Chapter title bar';

  @override
  String get novelsSettingsChapterTitleTop => 'Chapter title at the top';

  @override
  String novelsSettingsCharacters(int count) {
    return '$count characters';
  }

  @override
  String get novelsSettingsClock => 'Clock';

  @override
  String get novelsSettingsColumns => 'Columns';

  @override
  String get novelsSettingsColumnsFooter =>
      'Columns apply to paged mode. Auto columns show two pages side by side on a wide screen.';

  @override
  String get novelsSettingsContentFooter =>
      'The book\'s own styles apply to EPUB books only. Off, Yorin\'s typography wins. Auto turns the drop cap on for books and off for web novels.';

  @override
  String get novelsSettingsControlsHeader => 'Controls';

  @override
  String get novelsSettingsDarkAppearance => 'Dark appearance';

  @override
  String get novelsSettingsDim => 'Dim';

  @override
  String get novelsSettingsDimFooter =>
      'Dim darkens the page for night reading below the screen\'s lowest brightness.';

  @override
  String get novelsSettingsDropCap => 'Drop cap';

  @override
  String get novelsSettingsFollowSystem => 'Follow system light/dark';

  @override
  String get novelsSettingsFontHeader => 'Font';

  @override
  String get novelsSettingsFontImportFailed => 'Couldn\'t import the font';

  @override
  String get novelsSettingsFontSystemSans => 'System sans';

  @override
  String get novelsSettingsFontSystemSerif => 'System serif';

  @override
  String get novelsSettingsFooter => 'Footer';

  @override
  String get novelsSettingsHeader => 'Header';

  @override
  String get novelsSettingsHide => 'Hide';

  @override
  String get novelsSettingsHyphenate => 'Hyphenate';

  @override
  String get novelsSettingsImages => 'Images';

  @override
  String get novelsSettingsImportFont => 'Import a font…';

  @override
  String get novelsSettingsKeepScreenOn => 'Keep the screen on';

  @override
  String get novelsSettingsLeft => 'Left';

  @override
  String get novelsSettingsLetterSpacing => 'Letter spacing';

  @override
  String get novelsSettingsLightAppearance => 'Light appearance';

  @override
  String get novelsSettingsLimitLineLength => 'Limit the line length';

  @override
  String get novelsSettingsLineLength => 'Line length';

  @override
  String get novelsSettingsLineSpacing => 'Line spacing';

  @override
  String get novelsSettingsLinks => 'Links';

  @override
  String get novelsSettingsLowContrast =>
      'Text or links are below 4.5:1 against the background, so Yorin darkens or lightens them to keep them readable.';

  @override
  String get novelsSettingsMarginsHeader => 'Margins';

  @override
  String get novelsSettingsMode => 'Mode';

  @override
  String get novelsSettingsNoProfiles => 'No profiles yet.';

  @override
  String get novelsSettingsNothing => 'Nothing';

  @override
  String get novelsSettingsOn => 'On';

  @override
  String get novelsSettingsOnlyThisTitle => 'Only for this title';

  @override
  String get novelsSettingsPage => 'Page';

  @override
  String get novelsSettingsPageInBook => 'Page in book';

  @override
  String get novelsSettingsPageInChapter => 'Page in chapter';

  @override
  String get novelsSettingsPageTurn => 'Page turn';

  @override
  String get novelsSettingsPaged => 'Paged';

  @override
  String get novelsSettingsParagraphIndent => 'Paragraph indent';

  @override
  String get novelsSettingsParagraphSpacing => 'Paragraph spacing';

  @override
  String get novelsSettingsPerTitleFooter =>
      'Off: these settings apply to every novel.';

  @override
  String get novelsSettingsPercent => 'Percent';

  @override
  String get novelsSettingsPercentOfBook => 'Percent of book';

  @override
  String get novelsSettingsPercentOfChapter => 'Percent of chapter';

  @override
  String get novelsSettingsPreviewBook => 'Two Harbours';

  @override
  String get novelsSettingsPreviewChapter => 'A Letter';

  @override
  String get novelsSettingsPreviewChapterNumber => 'FIVE';

  @override
  String get novelsSettingsPreviewFooter => 'p. 4 of 12 · 7 min left';

  @override
  String get novelsSettingsPreviewLabel => 'Preview of the reading look';

  @override
  String get novelsSettingsPreviewParagraph =>
      'There was a letter on the table, folded twice, and the lamp burned late.';

  @override
  String get novelsSettingsProfileName => 'Name';

  @override
  String novelsSettingsProfilesFooter(int count) {
    return 'Up to $count profiles. Swipe a profile to delete it.';
  }

  @override
  String get novelsSettingsPublisherStyles => 'Use the book\'s own styles';

  @override
  String get novelsSettingsReadAloud => 'Read aloud';

  @override
  String get novelsSettingsReadAloudFooter =>
      'Start it from the reader\'s bar. The sentence being read is highlighted and the chapters follow each other.';

  @override
  String novelsSettingsRemoveFont(String font) {
    return 'Remove $font';
  }

  @override
  String get novelsSettingsResetAll => 'Reset all settings';

  @override
  String get novelsSettingsResetSection => 'Reset this section';

  @override
  String get novelsSettingsRight => 'Right';

  @override
  String get novelsSettingsSampleChapter => 'The Stair';

  @override
  String get novelsSettingsSampleTimeLeftBook => '5 h 2 min left';

  @override
  String get novelsSettingsSampleTimeLeftChapter => '7 min left';

  @override
  String get novelsSettingsSaveProfile =>
      'Save the current settings as a profile…';

  @override
  String get novelsSettingsSaveProfileMessage =>
      'A profile keeps all of these settings, so one tap brings them back.';

  @override
  String get novelsSettingsSaveProfileTitle => 'Save as a profile';

  @override
  String get novelsSettingsScroll => 'Scroll';

  @override
  String get novelsSettingsSecondsPerPage => 'Seconds per page';

  @override
  String get novelsSettingsSectionColours => 'Colours';

  @override
  String get novelsSettingsSectionContent => 'Content';

  @override
  String get novelsSettingsSectionPage => 'Page';

  @override
  String get novelsSettingsSectionProfiles => 'Profiles';

  @override
  String get novelsSettingsSectionReading => 'Reading';

  @override
  String get novelsSettingsSectionStatus => 'Status';

  @override
  String get novelsSettingsSectionText => 'Text';

  @override
  String get novelsSettingsSectionTurning => 'Turning';

  @override
  String get novelsSettingsSet => 'Set';

  @override
  String get novelsSettingsShow => 'Show';

  @override
  String get novelsSettingsSideMargins => 'Side margins';

  @override
  String get novelsSettingsSize => 'Size';

  @override
  String get novelsSettingsSmartQuotes => 'Smart quotes';

  @override
  String get novelsSettingsSpeed => 'Speed';

  @override
  String get novelsSettingsSpeedFast => 'Fast';

  @override
  String get novelsSettingsSpeedNormal => 'Normal';

  @override
  String get novelsSettingsSpeedSlow => 'Slow';

  @override
  String get novelsSettingsStatusFooter =>
      'Page numbers of a book are estimated from your font, size and margins. Scroll mode shows the same bars quietly over the text.';

  @override
  String get novelsSettingsStatusHeader => 'Status';

  @override
  String get novelsSettingsStatusPreview => 'Preview of the header and footer';

  @override
  String get novelsSettingsSwapTaps => 'Swap left and right taps';

  @override
  String get novelsSettingsSystemDefault => 'System default';

  @override
  String get novelsSettingsTapBack => 'Back';

  @override
  String get novelsSettingsTapBookmark => 'Bookmark';

  @override
  String novelsSettingsTapCell(int row, int column, String action) {
    return 'Row $row, column $column: $action';
  }

  @override
  String get novelsSettingsTapGridFooter =>
      'Tap a cell to change what it does; the menu cell shows or hides the bars.';

  @override
  String get novelsSettingsTapMenu => 'Menu';

  @override
  String get novelsSettingsTapNext => 'Next';

  @override
  String get novelsSettingsTapZones => 'Tap zones';

  @override
  String get novelsSettingsTapsHeader => 'Taps';

  @override
  String get novelsSettingsTextColour => 'Text';

  @override
  String get novelsSettingsThemeBlack => 'Black';

  @override
  String get novelsSettingsThemeCustom => 'Custom';

  @override
  String get novelsSettingsThemeHeader => 'Theme';

  @override
  String novelsSettingsThemeLabel(String theme) {
    return '$theme theme';
  }

  @override
  String get novelsSettingsThemeNight => 'Night';

  @override
  String get novelsSettingsThemePaper => 'Paper';

  @override
  String get novelsSettingsThemeSepia => 'Sepia';

  @override
  String get novelsSettingsTimeLeft => 'Time left';

  @override
  String get novelsSettingsTimeLeftInBook => 'Time left in book';

  @override
  String get novelsSettingsTimeLeftInChapter => 'Time left in chapter';

  @override
  String get novelsSettingsTitle => 'Reading';

  @override
  String get novelsSettingsTopBottomMargins => 'Top and bottom margins';

  @override
  String get novelsSettingsTurnCover => 'Cover';

  @override
  String get novelsSettingsTurnCurl => 'Curl';

  @override
  String get novelsSettingsTurnFade => 'Fade';

  @override
  String get novelsSettingsTurnNone => 'None';

  @override
  String get novelsSettingsTurnSlide => 'Slide';

  @override
  String get novelsSettingsTurningFooter =>
      'Scroll mode and Reduce Motion turn without an animation. Curl falls back to slide without 3D.';

  @override
  String get novelsSettingsVoice => 'Voice';

  @override
  String get novelsSettingsVolumeKeys => 'Turn pages with volume keys';

  @override
  String get novelsSettingsWeight => 'Weight';

  @override
  String get novelsSettingsWordSpacing => 'Word spacing';

  @override
  String get novelsSettingsZonesBottom => 'Bottom half';

  @override
  String get novelsSettingsZonesEdges => 'Left / right';

  @override
  String get novelsSettingsZonesGrid => '3 × 3 grid';

  @override
  String get novelsSettingsZonesSides => 'Wide sides';

  @override
  String get novelsSleepEndOfChapter => 'End of chapter';

  @override
  String novelsSleepMinutes(int minutes) {
    return '$minutes minutes';
  }

  @override
  String get novelsSourceImportedBooks => 'Imported books';

  @override
  String get novelsSourceNotInstalled => 'Source not installed';

  @override
  String get novelsSourcesActionFailed => 'Couldn\'t do that';

  @override
  String get novelsSourcesAdd => 'Add';

  @override
  String get novelsSourcesAddRepo => 'Add a repository';

  @override
  String get novelsSourcesAddRepoMessage =>
      'Yorin ships no repository. Paste the address of an LNReader-style plugins.json.';

  @override
  String get novelsSourcesAddRepoTitle => 'Add a plugin repository';

  @override
  String get novelsSourcesAddRepoToSee =>
      'Add a repository to see its plugins.';

  @override
  String get novelsSourcesAllInstalled =>
      'Every plugin of your repositories is installed.';

  @override
  String get novelsSourcesAvailable => 'Available';

  @override
  String novelsSourcesAvailableLanguage(String language) {
    return 'Available · $language';
  }

  @override
  String get novelsSourcesBookFilesBadge => 'BOOK FILES';

  @override
  String get novelsSourcesBroken => 'Broken: the file changed since install';

  @override
  String get novelsSourcesClearSearch => 'Clear search';

  @override
  String get novelsSourcesEmptyMessage =>
      'Sources are plugins from a repository you trust. Add a repository\'s link, then pick the sources you want from it.';

  @override
  String get novelsSourcesEmptyTitle => 'No novel sources yet';

  @override
  String get novelsSourcesEnterAddress =>
      'Enter the address of a plugin repository (https://…/plugins.json).';

  @override
  String get novelsSourcesFooter =>
      'Sources come from repositories you add. Yorin doesn\'t provide any.';

  @override
  String get novelsSourcesGet => 'Get';

  @override
  String get novelsSourcesImportInstead => 'Import a book file instead';

  @override
  String novelsSourcesInLibrary(int count) {
    return '$count in library';
  }

  @override
  String get novelsSourcesInstalled => 'Installed';

  @override
  String get novelsSourcesNeedsCheck => 'needs a check';

  @override
  String novelsSourcesNoMatch(String query) {
    return 'Nothing matches “$query”.';
  }

  @override
  String get novelsSourcesNoRepos => 'No repositories yet.';

  @override
  String get novelsSourcesPassCheck => 'Pass the check';

  @override
  String get novelsSourcesReinstall => 'Reinstall';

  @override
  String get novelsSourcesRemoveRepo => 'Remove repository';

  @override
  String get novelsSourcesRemoveRepoMessage => 'Its installed plugins stay.';

  @override
  String novelsSourcesRemoveRepoTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String novelsSourcesRepoInstalled(int count) {
    return '$count installed';
  }

  @override
  String novelsSourcesRepoMore(int count) {
    return '$count more';
  }

  @override
  String get novelsSourcesRepositories => 'Repositories';

  @override
  String get novelsSourcesSearch => 'Search sources, languages, repos';

  @override
  String get novelsSourcesSettings => 'Settings';

  @override
  String novelsSourcesShowAll(int count) {
    return 'Show all $count available';
  }

  @override
  String novelsSourcesSubtitle(int installed, int available, int repos) {
    String _temp0 = intl.Intl.pluralLogic(
      repos,
      locale: localeName,
      other: '$repos repositories',
      one: '1 repository',
    );
    return '$installed installed · $available available · $_temp0';
  }

  @override
  String novelsSourcesTabAvailable(int count) {
    return 'Available $count';
  }

  @override
  String novelsSourcesTabInstalled(int count) {
    return 'Installed $count';
  }

  @override
  String novelsSourcesTabRepos(int count) {
    return 'Repos $count';
  }

  @override
  String get novelsSourcesTitle => 'Book sources';

  @override
  String get novelsSourcesUpdateAll => 'Update all';

  @override
  String novelsSourcesUpdateTo(String version) {
    return 'update to $version';
  }

  @override
  String novelsSourcesUpdatesBanner(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources have updates',
      one: '1 source has an update',
    );
    return '$_temp0';
  }

  @override
  String get novelsSourcesWebNovelsBadge => 'WEB NOVELS';

  @override
  String get novelsStatusCancelled => 'Cancelled';

  @override
  String get novelsStatusCompleted => 'Completed';

  @override
  String get novelsStatusLicensed => 'Licensed';

  @override
  String get novelsStatusOnHiatus => 'On hiatus';

  @override
  String get novelsStatusOngoing => 'Ongoing';

  @override
  String get novelsStatusPublishingFinished => 'Publishing finished';

  @override
  String get novelsTrackerImportAdded => 'Added';

  @override
  String get novelsTrackerImportDone => 'Done';

  @override
  String novelsTrackerImportExplain(String trackers) {
    return 'Adds the novels on your $trackers lists to the library, in a category for each status. Novels you already have are linked. Open an added novel and choose Find in sources to read it.';
  }

  @override
  String get novelsTrackerImportLinked => 'Linked';

  @override
  String get novelsTrackerImportLogIn =>
      'Log in to AniList, MyAnimeList or Hardcover in Settings → Tracking first.';

  @override
  String get novelsTrackerImportProblems => 'Problems';

  @override
  String get novelsTrackerImportRun => 'Import novel lists';

  @override
  String get novelsTrackerImportTitle => 'Import from trackers';

  @override
  String get novelsTrackerImportUnsupported =>
      'Importing a list works with AniList, MyAnimeList and Hardcover.';

  @override
  String get novelsUnavailableMessage => 'Not available in this build.';

  @override
  String novelsUpdateFailed(int count) {
    return '$count couldn\'t update';
  }

  @override
  String novelsUpdateNewChapters(int chapters, int novels) {
    String _temp0 = intl.Intl.pluralLogic(
      novels,
      locale: localeName,
      other: '$novels novels',
      one: '1 novel',
    );
    String _temp1 = intl.Intl.pluralLogic(
      novels,
      locale: localeName,
      other: '$novels novels',
      one: '1 novel',
    );
    String _temp2 = intl.Intl.pluralLogic(
      chapters,
      locale: localeName,
      other: '$chapters new chapters in $_temp0',
      one: '1 new chapter in $_temp1',
    );
    return '$_temp2';
  }

  @override
  String get novelsUpdateNothingNew => 'Nothing new';

  @override
  String get novelsUpdateNothingToUpdate =>
      'Nothing to update here. Books and imported files have no source to check.';

  @override
  String get readerAlwaysShowChapterTransition =>
      'Always show chapter transition';

  @override
  String get readerAndroidFooter =>
      'Options of the Android app\'s reader, kept when you update from it.';

  @override
  String get readerAndroidHeader => 'Android reader';

  @override
  String readerAutoScrollSpeed(String speed) {
    return 'Auto-scroll speed $speed';
  }

  @override
  String readerAutoScrollSpeedValue(int speed) {
    return '$speed pt/s';
  }

  @override
  String readerAutoTurnEvery(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: 'Auto turn every $seconds seconds',
      one: 'Auto turn every 1 second',
    );
    return '$_temp0';
  }

  @override
  String get readerBackground => 'Background';

  @override
  String get readerBackgroundBlack => 'Black';

  @override
  String get readerBackgroundGray => 'Gray';

  @override
  String get readerBackgroundSmartPage => 'Smart (by page)';

  @override
  String get readerBackgroundSmartPageTheme => 'Smart (by page and theme)';

  @override
  String get readerBackgroundWhite => 'White';

  @override
  String get readerBarButtonPageSettings => 'Page settings';

  @override
  String get readerBarButtonsFooter =>
      'The buttons of the Regular style\'s bottom bar, in order. Translate also shows under the gear in Minimal.';

  @override
  String get readerBarButtonsHeader => 'Bottom bar buttons';

  @override
  String get readerBarCaptionContinuous => 'Continuous';

  @override
  String get readerBarCaptionPage => 'Page';

  @override
  String get readerBarCaptionPause => 'Pause';

  @override
  String get readerBarCaptionWeb => 'Web';

  @override
  String get readerBarOriginal => 'Original';

  @override
  String get readerBarTip =>
      'New: translate pages here. You can remove it or change these buttons in Reader settings › Interface.';

  @override
  String get readerBarTipCustomise => 'Customise';

  @override
  String get readerBarTipGotIt => 'Got it';

  @override
  String get readerBarTranslated => 'Translated';

  @override
  String get readerBehaviourHeader => 'Behaviour';

  @override
  String get readerBlendMode => 'Blend mode';

  @override
  String get readerBookmark => 'Bookmark';

  @override
  String get readerBookmarkPageMessage => 'Find it again on the series\' page.';

  @override
  String get readerBookmarkPageNote => 'Note (optional)';

  @override
  String readerBookmarkPageTitle(int page) {
    return 'Bookmark page $page';
  }

  @override
  String get readerBrightness => 'Brightness';

  @override
  String get readerCapture => 'Capture';

  @override
  String get readerChapterButtons => 'Previous / next chapter buttons';

  @override
  String get readerChapterInfo => 'Chapter info';

  @override
  String get readerChapterInfoHint => 'Opens the series\' details';

  @override
  String readerChapterShort(String number) {
    return 'Ch $number';
  }

  @override
  String get readerCloseReader => 'Close reader';

  @override
  String get readerColorFilterModeDarken => 'Darken';

  @override
  String get readerColorFilterModeLighten => 'Lighten';

  @override
  String get readerColorFilterModeMultiply => 'Multiply';

  @override
  String get readerColorFilterModeNormal => 'Default';

  @override
  String get readerColorFilterModeOverlay => 'Overlay';

  @override
  String get readerColorFilterModeScreen => 'Screen';

  @override
  String get readerColourFilter => 'Colour filter';

  @override
  String get readerCropBorders => 'Crop borders';

  @override
  String get readerCropBordersOffLabel => 'Crop borders, off';

  @override
  String get readerCropBordersOnLabel => 'Crop borders, on';

  @override
  String get readerCustomBrightness => 'Custom brightness';

  @override
  String get readerDefaultReadingMode => 'Default reading mode';

  @override
  String readerDefaultValue(String value) {
    return 'Default ($value)';
  }

  @override
  String get readerDisallowNonAscii => 'Plain ASCII file names';

  @override
  String get readerDisplayFooter =>
      'The side slider is J2K\'s vertical seekbar, with a tick per page.';

  @override
  String get readerDisplayHeader => 'Display';

  @override
  String get readerDoubleTapSpeed => 'Double tap animation speed';

  @override
  String get readerDoubleTapSpeedFast => 'Fast';

  @override
  String get readerDoubleTapSpeedNone => 'No animation';

  @override
  String get readerDoubleTapSpeedNormal => 'Normal';

  @override
  String get readerDoubleTapToZoom => 'Double tap to zoom';

  @override
  String get readerDrawUnderCutout => 'Draw under the display cutout';

  @override
  String get readerDualPageInvert => 'Invert split order';

  @override
  String get readerDualPageSplit => 'Split wide pages';

  @override
  String get readerEditShortcuts => 'Edit shortcuts…';

  @override
  String get readerEnhancePages => 'Enhance low-resolution pages';

  @override
  String get readerFilterBlue => 'Blue';

  @override
  String get readerFilterColour => 'Filter colour';

  @override
  String get readerFilterColoursGrid => 'Grid';

  @override
  String get readerFilterColoursSliders => 'Sliders';

  @override
  String get readerFilterColoursTitle => 'Colours';

  @override
  String get readerFilterGreen => 'Green';

  @override
  String get readerFilterHeader => 'Filter';

  @override
  String get readerFilterOpacity => 'Opacity';

  @override
  String get readerFilterRed => 'Red';

  @override
  String get readerFlash => 'Flash on page change';

  @override
  String get readerFlashBlack => 'Black';

  @override
  String get readerFlashColor => 'Flash colour';

  @override
  String readerFlashDuration(int ms) {
    return 'Flash duration $ms ms';
  }

  @override
  String readerFlashInterval(int pages) {
    return 'Flash every $pages pages';
  }

  @override
  String get readerFlashWhite => 'White';

  @override
  String get readerFlashWhiteBlack => 'White, then black';

  @override
  String get readerFolderPerManga => 'Save pages in a folder per manga';

  @override
  String get readerFullscreen => 'Fullscreen';

  @override
  String get readerGeneralHeader => 'General';

  @override
  String get readerGeneralSeriesFooter =>
      'Each series can have its own rotation, filters and auto-scroll speed, set from the reader\'s quick settings.';

  @override
  String get readerGrayscale => 'Grayscale';

  @override
  String get readerHandoffDownloaded => 'Downloaded';

  @override
  String readerHandoffFinished(String chapter) {
    return 'Finished $chapter';
  }

  @override
  String readerHandoffNext(String chapter) {
    return 'Next: $chapter';
  }

  @override
  String get readerHandoffNoNext => 'No next chapter';

  @override
  String get readerHandoffNotDownloaded => 'Not downloaded';

  @override
  String get readerHandoffOnDevice => 'On device';

  @override
  String readerHandoffPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages',
      one: '1 page',
    );
    return '$_temp0';
  }

  @override
  String get readerHideControlsWhenScrolling => 'Hide controls when scrolling';

  @override
  String get readerHideMenu => 'Hide menu';

  @override
  String get readerHideThreshold => 'Hide controls sensitivity';

  @override
  String get readerHideThresholdHigh => 'High';

  @override
  String get readerHideThresholdHighest => 'Highest';

  @override
  String get readerHideThresholdLow => 'Low';

  @override
  String get readerHideThresholdLowest => 'Lowest';

  @override
  String get readerInvertDoublePages => 'Invert double pages';

  @override
  String get readerInvertTapping => 'Invert tapping';

  @override
  String get readerInvertTappingBoth => 'Both';

  @override
  String get readerInvertTappingHorizontal => 'Horizontal';

  @override
  String get readerInvertTappingNone => 'None';

  @override
  String get readerInvertTappingVertical => 'Vertical';

  @override
  String get readerInvertedColours => 'Inverted colours';

  @override
  String get readerKeepScreenOn => 'Keep screen on';

  @override
  String get readerLandscapeZoom => 'Zoom landscape images';

  @override
  String get readerLoadAheadOnlyOverWifi => 'Load ahead only on Wi-Fi';

  @override
  String get readerLoadAheadOnlyOverWifiSummary =>
      'Saves mobile data by loading only the pages near the one you\'re reading';

  @override
  String get readerLockRotation => 'Lock rotation';

  @override
  String get readerLongCaptureBottomHandle => 'Bottom of the selection';

  @override
  String get readerLongCaptureHint =>
      'Drag the handles · scroll to reach further';

  @override
  String get readerLongCaptureSelectScreen => 'Select the screen';

  @override
  String readerLongCaptureSize(String width, String height, String pages) {
    return '$width × $height px · $pages';
  }

  @override
  String get readerLongCaptureStylise => 'Stylise';

  @override
  String readerLongCaptureTooLong(String height) {
    return 'Too long: the image stops at the orange line ($height px)';
  }

  @override
  String get readerLongCaptureTopHandle => 'Top of the selection';

  @override
  String get readerLongCaptureUnreadable => 'The pages could not be read';

  @override
  String get readerLongCaptureWaiting => 'Waiting for the pages to load…';

  @override
  String get readerLongStripDisplayFooter =>
      'Enhance upscales and lightly sharpens pages narrower than the screen. Very tall pages are shown in slices, so they open faster and use less memory.';

  @override
  String get readerLongStripDisplayHeader => 'Long strip display';

  @override
  String get readerLongStripHeader => 'Long strip';

  @override
  String get readerLongTapActions => 'Long tap for page actions';

  @override
  String get readerMakingScreenshot => 'Making the screenshot';

  @override
  String get readerMinimalButtonAutoScroll => 'Auto-scroll on/off';

  @override
  String get readerMinimalButtonBookmarkChapter => 'Bookmark chapter';

  @override
  String get readerMinimalButtonBookmarkPage => 'Bookmark page';

  @override
  String get readerMinimalButtonChapters => 'Chapters';

  @override
  String get readerMinimalButtonCropBorders => 'Crop borders';

  @override
  String get readerMinimalButtonLongScreenshot => 'Long screenshot';

  @override
  String get readerMinimalButtonReadingMode => 'Reading mode';

  @override
  String get readerMinimalButtonRotationLock => 'Rotation lock';

  @override
  String get readerMinimalButtonSavePage => 'Save page to Photos';

  @override
  String get readerMinimalButtonSharePage => 'Share page';

  @override
  String get readerMinimalButtonSleepTimer => 'Sleep timer';

  @override
  String get readerMinimalButtonStylisedScreenshot => 'Stylised screenshot';

  @override
  String get readerMinimalButtons => 'Buttons';

  @override
  String get readerMinimalButtonsAddHint => 'Adds this button';

  @override
  String get readerMinimalButtonsAvailableHeader => 'Available';

  @override
  String readerMinimalButtonsCount(int count, int max) {
    return '$count of $max';
  }

  @override
  String get readerMinimalButtonsEmpty => 'No buttons';

  @override
  String get readerMinimalButtonsFooter =>
      'Use the arrows to reorder, or remove a button to add another.';

  @override
  String readerMinimalButtonsFullFooter(int max) {
    return 'Up to $max buttons. Remove one to add another.';
  }

  @override
  String get readerMinimalButtonsNone => 'None';

  @override
  String get readerMinimalButtonsPosition => 'Buttons position';

  @override
  String get readerMinimalButtonsShownHeader => 'Shown, in order';

  @override
  String get readerMinimalButtonsSideLeft => 'Left';

  @override
  String get readerMinimalButtonsSideRight => 'Right';

  @override
  String get readerMinimalSliderHeight => 'Slider height';

  @override
  String get readerMinimalSliderPlacementHigh => 'High';

  @override
  String get readerMinimalSliderPlacementLow => 'Low';

  @override
  String get readerMinimalSliderPlacementLowerMiddle => 'Lower middle';

  @override
  String get readerMinimalSliderPlacementMiddle => 'Middle';

  @override
  String get readerMinimalSliderPosition => 'Slider position';

  @override
  String get readerMinimalSliderSideBottom => 'Bottom';

  @override
  String get readerMinimalSliderSideLeft => 'Left';

  @override
  String get readerMinimalSliderSideRight => 'Right';

  @override
  String get readerMinimalStyleFooter => 'Buttons sit under the settings gear.';

  @override
  String get readerMinimalStyleHeader => 'Minimal style';

  @override
  String readerMinimalSubtitle(String number, String chapter) {
    return 'Ch. $number · $chapter';
  }

  @override
  String get readerMissingChapterMessage =>
      'Open a chapter from a title’s page.';

  @override
  String get readerMissingChapterTitle => 'No chapter to open';

  @override
  String readerMissingChapters(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters may be missing',
      one: '1 chapter may be missing',
    );
    return '$_temp0';
  }

  @override
  String get readerModeContinuousVertical => 'Continuous vertical';

  @override
  String get readerModeLeftToRight => 'Left to right';

  @override
  String get readerModeLongStrip => 'Long strip';

  @override
  String get readerModeRightToLeft => 'Right to left';

  @override
  String get readerModeVertical => 'Vertical';

  @override
  String get readerMoveDown => 'Move down';

  @override
  String get readerMoveUp => 'Move up';

  @override
  String get readerNavigateToPan => 'Navigate to pan';

  @override
  String get readerNextPage => 'Next page';

  @override
  String get readerOpenInWebView => 'Open in WebView';

  @override
  String get readerOrientationDefaultOrientation => 'Default';

  @override
  String get readerOrientationFree => 'Follow device';

  @override
  String get readerOrientationLandscape => 'Landscape';

  @override
  String get readerOrientationLockedCurrent => 'Locked to current';

  @override
  String get readerOrientationLockedLandscape => 'Locked landscape';

  @override
  String get readerOrientationLockedPortrait => 'Locked portrait';

  @override
  String get readerOrientationPortrait => 'Portrait';

  @override
  String get readerPageActionCapturePart => 'Capture part of the page';

  @override
  String get readerPageActionLongFromHere => 'Long screenshot from here';

  @override
  String get readerPageActionSave => 'Save to Photos';

  @override
  String get readerPageActionSetCover => 'Set as cover';

  @override
  String get readerPageActions => 'Page actions';

  @override
  String get readerPageBookmarkOpenHint => 'Opens the page';

  @override
  String readerPageBookmarkRow(String chapter, int page) {
    return '$chapter · Page $page';
  }

  @override
  String readerPageBookmarksHeader(int count) {
    return 'Page bookmarks ($count)';
  }

  @override
  String get readerPageGap => 'Page gap';

  @override
  String readerPageLabel(int page) {
    return 'Page $page';
  }

  @override
  String get readerPageLayout => 'Page layout';

  @override
  String get readerPageLayoutAutomatic => 'Automatic';

  @override
  String get readerPageLayoutDual => 'Double pages';

  @override
  String get readerPageLayoutSingle => 'Single page';

  @override
  String readerPageNumberLabel(int page, int count) {
    return 'Page $page of $count';
  }

  @override
  String get readerPageNumberWhileReading => 'Page number while reading';

  @override
  String readerPageOf(int page, int count) {
    return '$page of $count';
  }

  @override
  String get readerPageSlider => 'Page slider';

  @override
  String get readerPageSliderLabel => 'Page';

  @override
  String get readerPageTransitions => 'Page turn animation';

  @override
  String get readerPageWidth => 'Page width';

  @override
  String get readerPageWidthFull => 'Full';

  @override
  String get readerPagedDisplayHeader => 'Paged display';

  @override
  String get readerPagedHeader => 'Paged';

  @override
  String get readerPanelByPanel => 'Panel by panel';

  @override
  String get readerPanelHide => 'Hide panel';

  @override
  String get readerPanelShow => 'Show panel';

  @override
  String get readerPanelTabChapters => 'Chapters';

  @override
  String get readerPanelTabControls => 'Controls';

  @override
  String get readerPanelWidth => 'Panel width';

  @override
  String readerPanelWidthValue(int width) {
    return '$width points';
  }

  @override
  String get readerPauseAutoScroll => 'Pause auto-scroll';

  @override
  String readerPercent(int percent) {
    return '$percent%';
  }

  @override
  String readerPreloadPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Preload $count pages',
      one: 'Preload 1 page',
    );
    return '$_temp0';
  }

  @override
  String get readerPreviousPage => 'Previous page';

  @override
  String get readerQuickAllSettings => 'All settings';

  @override
  String get readerQuickAutoScroll => 'Auto-scroll';

  @override
  String get readerQuickAutoScrollSpeed => 'Auto-scroll speed';

  @override
  String get readerQuickAutoScrollSpeedReset => 'Use default auto-scroll speed';

  @override
  String get readerQuickAutoTurn => 'Auto turn';

  @override
  String get readerQuickBlend => 'Blend';

  @override
  String get readerQuickBrightnessAuto => 'Auto';

  @override
  String get readerQuickDoubleTapZoom => 'Double tap zoom';

  @override
  String get readerQuickEnhance => 'Enhance';

  @override
  String get readerQuickInvert => 'Invert';

  @override
  String get readerQuickModeDefault => 'Reading mode · Default';

  @override
  String get readerQuickModeSeries => 'Reading mode · This series';

  @override
  String get readerQuickPause => 'Pause';

  @override
  String get readerQuickScale => 'Scale';

  @override
  String get readerQuickSecondsPerPage => 'Seconds per page';

  @override
  String get readerQuickSeriesFiltersNote =>
      'Brightness and filters are saved for this series';

  @override
  String get readerQuickSeriesReadingNote =>
      'Mode, scale and crop are saved for this series';

  @override
  String get readerQuickSettingsTitle => 'Quick settings';

  @override
  String get readerQuickShift => 'Shift';

  @override
  String get readerQuickTabFilter => 'Filter';

  @override
  String get readerQuickTabReading => 'Reading';

  @override
  String get readerQuickTapToPan => 'Tap to pan';

  @override
  String get readerQuickUsingDefaults => 'Using your default reader settings';

  @override
  String get readerQuickZoomStart => 'Zoom start';

  @override
  String get readerReadingMode => 'Reading mode';

  @override
  String get readerRemoveBookmark => 'Remove bookmark';

  @override
  String get readerRemoveChapterBookmark => 'Remove chapter bookmark';

  @override
  String get readerRemovePageBookmark => 'Remove page bookmark';

  @override
  String get readerRotateWide => 'Rotate wide pages to fit';

  @override
  String get readerRotateWideInvert => 'Flip orientation of rotated wide pages';

  @override
  String get readerRotation => 'Rotation';

  @override
  String get readerScaleType => 'Scale type';

  @override
  String get readerScaleTypeFitHeight => 'Fit height';

  @override
  String get readerScaleTypeFitScreen => 'Fit screen';

  @override
  String get readerScaleTypeFitWidth => 'Fit width';

  @override
  String get readerScaleTypeOriginal => 'Original size';

  @override
  String get readerScaleTypeSmartFit => 'Smart fit';

  @override
  String get readerScaleTypeStretch => 'Stretch';

  @override
  String readerSecondsShort(int seconds) {
    return '${seconds}s';
  }

  @override
  String get readerSeriesFooter =>
      'Scale, zoom start and crop can also be kept for this series from the quick settings. Panel by panel zooms from panel to panel in the paged modes.';

  @override
  String get readerSeriesHeader => 'For this series';

  @override
  String get readerSeriesUseDefaults => 'Use default settings for this series';

  @override
  String get readerSettingsButton => 'Settings';

  @override
  String get readerSettingsTabInterface => 'Interface';

  @override
  String get readerSettingsTabReading => 'Reading';

  @override
  String get readerSettingsTitle => 'Reader settings';

  @override
  String get readerShare => 'Share';

  @override
  String get readerShiftDoublePages => 'Shift double pages';

  @override
  String get readerShortcutAutoScroll => 'Auto-scroll on/off';

  @override
  String get readerShortcutBookmarkPage => 'Bookmark page';

  @override
  String get readerShortcutChapters => 'Chapters';

  @override
  String get readerShortcutCropBorders => 'Crop borders';

  @override
  String get readerShortcutGestureDoubleTap => 'double tap';

  @override
  String get readerShortcutGestureLongPress => 'long press';

  @override
  String get readerShortcutGestureSwipeLeft => 'swipe ←';

  @override
  String get readerShortcutGestureSwipeRight => 'swipe →';

  @override
  String get readerShortcutLongScreenshot => 'Long screenshot';

  @override
  String get readerShortcutNextChapter => 'Next chapter';

  @override
  String get readerShortcutNone => 'None';

  @override
  String get readerShortcutPreviousChapter => 'Previous chapter';

  @override
  String get readerShortcutReadingMode => 'Reading mode';

  @override
  String get readerShortcutSavePage => 'Save page to Photos';

  @override
  String get readerShortcutSelectText => 'Select text';

  @override
  String get readerShortcutSharePage => 'Share page';

  @override
  String get readerShortcutSleepTimer => 'Sleep timer';

  @override
  String get readerShortcutStylisedScreenshot => 'Stylised screenshot';

  @override
  String get readerShortcutsDoubleTap => 'Double tap';

  @override
  String get readerShortcutsHeader => 'Shortcuts button (Minimal)';

  @override
  String get readerShortcutsLongPress => 'Long press';

  @override
  String get readerShortcutsMenuHint => 'Opens the shortcuts menu';

  @override
  String get readerShortcutsMenuTitle => 'Shortcuts';

  @override
  String get readerShortcutsShow => 'Show shortcuts';

  @override
  String get readerShortcutsSwipeLeft => 'Swipe left';

  @override
  String get readerShortcutsSwipeRight => 'Swipe right';

  @override
  String get readerShortcutsTap => 'Tap';

  @override
  String get readerShotLayoutChip => 'Glass chip';

  @override
  String get readerShotLayoutFooter => 'Footer';

  @override
  String get readerShotLayoutNone => 'None';

  @override
  String readerShotPage(int page) {
    return 'Page $page';
  }

  @override
  String readerShotPageOf(int page, int total) {
    return 'Page $page of $total';
  }

  @override
  String readerShotPages(int first, int last) {
    return 'Pages $first–$last';
  }

  @override
  String readerShotPagesOf(int first, int last, int total) {
    return 'Pages $first–$last of $total';
  }

  @override
  String get readerShotTitle => 'Screenshot';

  @override
  String get readerShowMenu => 'Show menu';

  @override
  String get readerShowOnScreenFooter =>
      'The page number is a small pill at the bottom while the controls are hidden.';

  @override
  String get readerShowOnScreenHeader => 'Show on screen';

  @override
  String get readerShowPageNumber => 'Show page number';

  @override
  String get readerShowPagePill => 'Show page pill';

  @override
  String get readerShowReadingMode => 'Show reading mode when opening';

  @override
  String get readerShowTapZonesOnOpen => 'Show tap zones when opening';

  @override
  String get readerShowWebButton => 'Show web page button';

  @override
  String readerSidePadding(int percent) {
    return 'Side padding $percent%';
  }

  @override
  String get readerSidePanel => 'Side panel';

  @override
  String get readerSidePanelFooter =>
      'Reader controls and the chapter list beside the pages. Drag its edge to resize it.';

  @override
  String get readerSkipDuplicate => 'Skip duplicate chapters';

  @override
  String get readerSkipFiltered => 'Skip filtered chapters';

  @override
  String get readerSkipRead => 'Skip read chapters';

  @override
  String get readerSleepAfterChapter => 'After this chapter';

  @override
  String get readerSleepChapterEndMessage =>
      'That\'s the end of the chapter. Tap to carry on.';

  @override
  String get readerSleepKeepReading => 'Keep reading';

  @override
  String get readerSleepLessThanMinute => 'Less than a minute left';

  @override
  String readerSleepMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String readerSleepMinutesLeft(int minutes) {
    return '$minutes min left';
  }

  @override
  String readerSleepRestartMessage(int minutes) {
    return 'Tap to carry on. The $minutes min timer starts again.';
  }

  @override
  String get readerSleepStillReading => 'Still reading?';

  @override
  String get readerSleepStopsAfterChapter => 'Stops after this chapter';

  @override
  String get readerSleepTurnOff => 'Turn off timer';

  @override
  String get readerSliderPlacementBottom => 'Bottom';

  @override
  String get readerSliderPlacementLeft => 'Side (left)';

  @override
  String get readerSliderPlacementRight => 'Side (right)';

  @override
  String get readerStepperDecrease => 'Decrease';

  @override
  String get readerStepperIncrease => 'Increase';

  @override
  String get readerStripGapNone => 'None';

  @override
  String readerStripGapPoints(int gap) {
    return '$gap pt';
  }

  @override
  String get readerStripWidePaddingSameAsSide => 'Same as side padding';

  @override
  String get readerStyleHeader => 'Style';

  @override
  String get readerStyleMinimal => 'Minimal';

  @override
  String get readerStyleMinimalDetail => 'Small glass controls at the edges';

  @override
  String get readerStyleRegular => 'Regular';

  @override
  String get readerStyleRegularDetail => 'All controls on screen';

  @override
  String get readerTapZoneMenu => 'Menu';

  @override
  String get readerTapZoneNext => 'Next';

  @override
  String get readerTapZonePrevious => 'Previous';

  @override
  String get readerTapZones => 'Tap zones';

  @override
  String get readerTapZonesDefault => 'Default';

  @override
  String get readerTapZonesDisabled => 'Disabled';

  @override
  String get readerTapZonesEdge => 'Edge';

  @override
  String get readerTapZonesKindle => 'Kindle-ish';

  @override
  String get readerTapZonesLShaped => 'L shaped';

  @override
  String get readerTapZonesRightAndLeft => 'Right and left';

  @override
  String get readerTitle => 'Reader';

  @override
  String get readerToastChapterBookmarkRemoved => 'Chapter bookmark removed';

  @override
  String get readerToastChapterBookmarked => 'Chapter bookmarked';

  @override
  String get readerToastCoverUpdated => 'Cover updated';

  @override
  String get readerToastCropOff => 'Crop borders off';

  @override
  String get readerToastCropOn => 'Crop borders on';

  @override
  String get readerToastEncodeFailed => 'The image could not be encoded.';

  @override
  String get readerToastLiveTextUnavailable =>
      'Live Text isn\'t available on this device';

  @override
  String get readerToastNoPageForCard => 'Go to a page to make a card';

  @override
  String get readerToastNoPageForScreenshot =>
      'Go to a page to take a screenshot';

  @override
  String get readerToastNoPreviousChapter => 'No previous chapter';

  @override
  String get readerToastPageBookmarkRemoved => 'Page bookmark removed';

  @override
  String get readerToastPageBookmarked => 'Page bookmarked';

  @override
  String get readerToastPageNotLoaded => 'The page has not loaded yet';

  @override
  String get readerToastPageUnreadable => 'The page could not be read';

  @override
  String get readerToastRotationLocked => 'Rotation locked';

  @override
  String get readerToastRotationUnlocked => 'Rotation unlocked';

  @override
  String get readerToastSaveFailed => 'The page could not be saved';

  @override
  String get readerToastSavedToPhotos => 'Saved to Photos';

  @override
  String get readerToastSharingUnavailable => 'Sharing is not available here.';

  @override
  String get readerTransitionFinished => 'Finished';

  @override
  String get readerTransitionKeepScrolling => 'Keep scrolling';

  @override
  String get readerTransitionKeepSwiping => 'Keep swiping to start it';

  @override
  String get readerTransitionLoadingPages => 'Loading pages…';

  @override
  String get readerTransitionNext => 'Next';

  @override
  String get readerTransitionNoNext => 'There\'s no next chapter';

  @override
  String get readerUnlockRotation => 'Unlock rotation';

  @override
  String get readerVerticalNavigator => 'Vertical navigator';

  @override
  String get readerVerticalNavigatorAll => 'All modes';

  @override
  String readerVerticalNavigatorHeight(int percent) {
    return 'Navigator height $percent%';
  }

  @override
  String get readerVerticalNavigatorOff => 'Off';

  @override
  String get readerVerticalNavigatorOnLeft => 'Navigator on the left';

  @override
  String get readerVerticalNavigatorPaged => 'Paged modes';

  @override
  String get readerVerticalNavigatorStrip => 'Long strip';

  @override
  String get readerVolumeKeys => 'Page with the volume keys';

  @override
  String get readerVolumeKeysInverted => 'Invert volume keys';

  @override
  String get readerWebtoonDisableZoomOut => 'Disable zoom out';

  @override
  String get readerWebtoonDoubleTapZoom =>
      'Double tap to zoom in the long strip';

  @override
  String get readerWideSidePadding => 'Side padding on iPad and landscape';

  @override
  String get readerZoomHeader => 'Zoom';

  @override
  String get readerZoomStartAutomatic => 'Automatic';

  @override
  String get readerZoomStartCenter => 'Center';

  @override
  String get readerZoomStartLeft => 'Left';

  @override
  String get readerZoomStartPosition => 'Zoom start position';

  @override
  String get readerZoomStartRight => 'Right';

  @override
  String recentlyAddedDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Added $count days ago',
      one: 'Added 1 day ago',
    );
    return '$_temp0';
  }

  @override
  String get recentlyAddedSeeAll => 'See all';

  @override
  String get recentlyAddedSeeAllHint =>
      'Opens the library sorted by date added';

  @override
  String get recentlyAddedTitle => 'Recently added';

  @override
  String get recentlyAddedToday => 'Added today';

  @override
  String recentsAddedAgo(String when) {
    return 'Added $when';
  }

  @override
  String get recentsAlwaysUpdate => 'Always update';

  @override
  String recentsAndMore(int count) {
    return 'and $count more';
  }

  @override
  String get recentsCategoriesToUpdate => 'Categories to update';

  @override
  String recentsChapterNumber(String number) {
    return 'Chapter $number';
  }

  @override
  String get recentsCheckingLibrary => 'Checking your library…';

  @override
  String get recentsChecksNothing => 'A library update would check nothing.';

  @override
  String get recentsClearHistory => 'Clear history';

  @override
  String get recentsClearHistoryConfirm => 'Clear all reading history?';

  @override
  String get recentsContinueReading => 'Continue reading';

  @override
  String get recentsContinueWatching => 'Continue watching';

  @override
  String get recentsCouldNotPlay => 'Couldn\'t play';

  @override
  String recentsDateDayFirst(String weekday, String month, int day) {
    return '$weekday, $day $month';
  }

  @override
  String recentsDateDayFirstYear(
    String weekday,
    String month,
    int day,
    String year,
  ) {
    return '$weekday, $day $month $year';
  }

  @override
  String recentsDateMonthFirst(String weekday, String month, int day) {
    return '$weekday, $month $day';
  }

  @override
  String recentsDateMonthFirstYear(
    String weekday,
    String month,
    int day,
    String year,
  ) {
    return '$weekday, $month $day, $year';
  }

  @override
  String recentsDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days ago',
      one: '1 day ago',
    );
    return '$_temp0';
  }

  @override
  String get recentsDetails => 'Details';

  @override
  String get recentsDisplayOptions => 'Display options';

  @override
  String get recentsDownloadButtonsAll => 'Always';

  @override
  String get recentsDownloadButtonsNone => 'Never';

  @override
  String get recentsDownloadButtonsOnlyDownloaded => 'Only downloaded';

  @override
  String get recentsDownloadButtonsOnlyUnread => 'Only unread';

  @override
  String get recentsDownloadButtonsUnreadOrDownloaded => 'Unread or downloaded';

  @override
  String recentsDurationDays(int count) {
    return '${count}d';
  }

  @override
  String recentsDurationHours(int count) {
    return '${count}h';
  }

  @override
  String recentsDurationMinutes(int count) {
    return '${count}m';
  }

  @override
  String get recentsEarlier => 'Earlier';

  @override
  String get recentsEmptyHistory => 'Nothing read recently';

  @override
  String get recentsEmptyMessage =>
      'Chapters you read and new chapters of your library appear here.';

  @override
  String get recentsEmptyUpdates => 'No recent updates';

  @override
  String recentsFetchedAgo(String when) {
    return 'Fetched $when';
  }

  @override
  String get recentsGroupingByDay => 'By day';

  @override
  String get recentsGroupingBySeries => 'By series';

  @override
  String get recentsGroupingByWeek => 'By week';

  @override
  String get recentsGroupingNever => 'Never';

  @override
  String recentsHoursAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hours ago',
      one: '1 hour ago',
    );
    return '$_temp0';
  }

  @override
  String recentsInDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'in $count days',
      one: 'in 1 day',
    );
    return '$_temp0';
  }

  @override
  String recentsInHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'in $count hours',
      one: 'in 1 hour',
    );
    return '$_temp0';
  }

  @override
  String recentsInMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'in $count minutes',
      one: 'in 1 minute',
    );
    return '$_temp0';
  }

  @override
  String recentsInMonths(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'in $count months',
      one: 'in 1 month',
    );
    return '$_temp0';
  }

  @override
  String recentsInSeconds(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'in $count seconds',
      one: 'in 1 second',
    );
    return '$_temp0';
  }

  @override
  String recentsInWeeks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'in $count weeks',
      one: 'in 1 week',
    );
    return '$_temp0';
  }

  @override
  String recentsInYears(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'in $count years',
      one: 'in 1 year',
    );
    return '$_temp0';
  }

  @override
  String recentsLastReadChapter(String number) {
    return 'Last read chapter $number';
  }

  @override
  String recentsLastReadName(String chapter) {
    return 'Last read: $chapter';
  }

  @override
  String get recentsLibraryUpdateSettings => 'Library update settings';

  @override
  String recentsListAndMore(String list, int count) {
    return '$list and $count more';
  }

  @override
  String get recentsMarkAllAsRead => 'Mark all as read';

  @override
  String get recentsMediaPageHistory => 'History';

  @override
  String get recentsMediaPageUpdates => 'Updates';

  @override
  String recentsMinutesAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutes ago',
      one: '1 minute ago',
    );
    return '$_temp0';
  }

  @override
  String recentsMonth(String month) {
    String _temp0 = intl.Intl.selectLogic(month, {
      'january': 'January',
      'february': 'February',
      'march': 'March',
      'april': 'April',
      'may': 'May',
      'june': 'June',
      'july': 'July',
      'august': 'August',
      'september': 'September',
      'october': 'October',
      'november': 'November',
      'december': 'December',
      'other': '$month',
    });
    return '$_temp0';
  }

  @override
  String recentsMonthsAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count months ago',
      one: '1 month ago',
    );
    return '$_temp0';
  }

  @override
  String get recentsMovie => 'Movie';

  @override
  String recentsNamesAnd(String list, String last) {
    return '$list and $last';
  }

  @override
  String get recentsNeverUpdateThis => 'Never update this';

  @override
  String get recentsNeverUpdates => 'Never updates';

  @override
  String get recentsNewAdditions => 'New additions';

  @override
  String get recentsNewBadge => 'NEW';

  @override
  String recentsNewChapterCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new chapters',
      one: '1 new chapter',
    );
    return '$_temp0';
  }

  @override
  String get recentsNewChapters => 'New chapters';

  @override
  String get recentsNewEpisodes => 'New episodes';

  @override
  String get recentsNoMatches => 'No matches.';

  @override
  String get recentsNoNewChapters => 'No new chapters';

  @override
  String get recentsNoNewChaptersMessage =>
      'Chapters found when your library updates show up here.';

  @override
  String get recentsNoNewEpisodes => 'No new episodes';

  @override
  String get recentsNoNewEpisodesMessage =>
      'New episodes of titles in your library show up here. Pull down to check now.';

  @override
  String get recentsNothingRead => 'Nothing read yet';

  @override
  String get recentsNothingReadMessage =>
      'Books you read show up here, with the chapter you stopped at.';

  @override
  String get recentsNothingSkipped => 'Nothing is skipped.';

  @override
  String get recentsNothingWatched => 'Nothing watched yet';

  @override
  String get recentsNothingWatchedMessage =>
      'Episodes you watch show up here, with where you left off.';

  @override
  String get recentsNovelFinished => 'Finished';

  @override
  String get recentsOpenManga => 'Open manga';

  @override
  String get recentsOpensSeriesHint => 'Opens the series';

  @override
  String get recentsOptionCollapse => 'Collapse grouped chapters';

  @override
  String get recentsOptionDownloadButtons => 'Show download buttons';

  @override
  String get recentsOptionGroupChapters => 'Group chapters';

  @override
  String get recentsOptionReadInAll => 'Show read chapters in Grouped and All';

  @override
  String get recentsOptionRecentlyAdded => 'Show recently added';

  @override
  String get recentsOptionRecentlyAddedDetail =>
      'A row of titles added to your library in the last 30 days, above the list.';

  @override
  String get recentsOptionRemoveHistory => 'Show remove from history';

  @override
  String get recentsOptionRemoveHistoryDetail =>
      'Swipe or hold a history row to remove it.';

  @override
  String get recentsOptionSortFetched => 'Sort by fetched time';

  @override
  String get recentsOptionStatsCard => 'Reading stats card';

  @override
  String get recentsOptionStatsCardDetail =>
      'Your streak and the last 7 days of reading, above the list.';

  @override
  String get recentsOptionTitleFirst => 'Show title first';

  @override
  String get recentsOptionToday => 'Today\'s reading';

  @override
  String get recentsOptionTodayDetail =>
      'Chapters and time read today, at the top. Tap it for today\'s chapters.';

  @override
  String get recentsOptionUpdatedTime => 'Show updated time';

  @override
  String get recentsOptionsTabGeneral => 'General';

  @override
  String get recentsOptionsTabHistory => 'History';

  @override
  String get recentsOptionsTabUpdates => 'Updates';

  @override
  String recentsPagesLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages left',
      one: '1 page left',
    );
    return '$_temp0';
  }

  @override
  String get recentsPreviewFilterSkipped => 'Skipped';

  @override
  String get recentsPreviewFilterWillUpdate => 'Will update';

  @override
  String recentsPreviewSummary(int checked, int skipped) {
    return '$checked will be checked · $skipped skipped';
  }

  @override
  String recentsReadAgo(String when) {
    return 'Read $when';
  }

  @override
  String get recentsRecaps => 'Weekly & monthly recaps';

  @override
  String recentsRelativeLast(String unit) {
    String _temp0 = intl.Intl.selectLogic(unit, {
      'year': 'last year',
      'month': 'last month',
      'week': 'last week',
      'day': 'last day',
      'hour': 'last hour',
      'minute': 'last minute',
      'second': 'last second',
      'other': 'last $unit',
    });
    return '$_temp0';
  }

  @override
  String recentsRelativeNext(String unit) {
    String _temp0 = intl.Intl.selectLogic(unit, {
      'year': 'next year',
      'month': 'next month',
      'week': 'next week',
      'day': 'next day',
      'hour': 'next hour',
      'minute': 'next minute',
      'second': 'next second',
      'other': 'next $unit',
    });
    return '$_temp0';
  }

  @override
  String get recentsRelativeNow => 'now';

  @override
  String recentsRelativeThis(String unit) {
    String _temp0 = intl.Intl.selectLogic(unit, {
      'year': 'this year',
      'month': 'this month',
      'week': 'this week',
      'day': 'this day',
      'hour': 'this hour',
      'minute': 'this minute',
      'second': 'this second',
      'other': 'this $unit',
    });
    return '$_temp0';
  }

  @override
  String get recentsRelativeToday => 'today';

  @override
  String get recentsRelativeTomorrow => 'tomorrow';

  @override
  String get recentsRelativeYesterday => 'yesterday';

  @override
  String get recentsRemoveAllHistory => 'Remove all history';

  @override
  String get recentsRemoveFromHistory => 'Remove from history';

  @override
  String get recentsRestrictionCompleted => 'Skip completed series';

  @override
  String get recentsRestrictionHasUnread => 'Skip series with unread chapters';

  @override
  String get recentsRestrictionNotStarted => 'Skip series not started';

  @override
  String get recentsRestrictionOutsideReleasePeriod =>
      'Predict next release time';

  @override
  String get recentsRestrictionTrackerFinished =>
      'Skip completed or dropped on a tracker';

  @override
  String get recentsRetryDownload => 'Retry download';

  @override
  String get recentsSearchPlaceholder => 'Search recents';

  @override
  String get recentsSearchSeries => 'Search series';

  @override
  String recentsSecondsAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count seconds ago',
      one: '1 second ago',
    );
    return '$_temp0';
  }

  @override
  String get recentsShow => 'Show';

  @override
  String get recentsShowFewerChapters => 'Show fewer chapters';

  @override
  String get recentsShowMoreChapters => 'Show more chapters';

  @override
  String get recentsSkipCompleted => 'Completed';

  @override
  String get recentsSkipCompletedDetail =>
      'The source lists these as completed, so no new chapters are expected.';

  @override
  String get recentsSkipExcludedCategory => 'Excluded category';

  @override
  String get recentsSkipExcludedCategoryDetail =>
      'In a category excluded from library updates. Exclusions win over inclusions.';

  @override
  String get recentsSkipHasUnread => 'Has unread chapters';

  @override
  String get recentsSkipHasUnreadDetail => 'These still have unread chapters.';

  @override
  String get recentsSkipNotIncluded => 'Not in included categories';

  @override
  String get recentsSkipNotIncludedDetail =>
      'Library updates only check the categories you included, and these are in none of them.';

  @override
  String get recentsSkipNotStarted => 'Not started';

  @override
  String get recentsSkipNotStartedDetail =>
      'You haven\'t started reading these.';

  @override
  String get recentsSkipOnlyFetchOnce => 'Never updated';

  @override
  String get recentsSkipOnlyFetchOnceDetail =>
      'Set to never update. Use \"Always update\" on a series to check it again.';

  @override
  String get recentsSkipOutsideCategory => 'Other categories';

  @override
  String get recentsSkipOutsideCategoryDetail =>
      'Not in the category being updated.';

  @override
  String get recentsSkipOutsideReleasePeriod => 'No release expected';

  @override
  String get recentsSkipOutsideReleasePeriodDetail =>
      'Skipped because no release was expected today.';

  @override
  String get recentsSkipTrackerFinished => 'Completed or dropped on a tracker';

  @override
  String get recentsSkipTrackerFinishedDetail =>
      'You marked these completed or dropped on a tracker.';

  @override
  String get recentsSpokenInLibrary => 'in library';

  @override
  String get recentsSpokenTracked => 'tracked';

  @override
  String recentsStatsChapters(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
      one: '1 chapter',
    );
    return '$_temp0';
  }

  @override
  String recentsStatsChaptersUnit(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'chapters',
      one: 'chapter',
    );
    return '$_temp0';
  }

  @override
  String recentsStatsDaysUnit(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'days',
      one: 'day',
    );
    return '$_temp0';
  }

  @override
  String get recentsStatsHint => 'Opens statistics';

  @override
  String get recentsStatsLabel => 'Reading stats';

  @override
  String get recentsStatsLast7Days => 'Last 7 days';

  @override
  String recentsStatsSpoken(String streak, String chapters, String time) {
    return '$streak. $chapters and $time read in the last 7 days.';
  }

  @override
  String recentsStatsStreak(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count day streak',
      one: '1 day streak',
    );
    return '$_temp0';
  }

  @override
  String get recentsThisWeek => 'This week';

  @override
  String get recentsTitle => 'Recents';

  @override
  String get recentsToday => 'Today';

  @override
  String get recentsTodayNothing => 'Nothing yet';

  @override
  String recentsTodaySpoken(String value) {
    return 'Today, $value';
  }

  @override
  String get recentsUpdateTheseNow => 'Update these now';

  @override
  String recentsUpdatedProgress(int done, int total) {
    return 'Updated $done of $total';
  }

  @override
  String recentsUpdatingProgress(int done, int total) {
    return 'Updating $done of $total…';
  }

  @override
  String get recentsViewAllUpdates => 'View all updates';

  @override
  String get recentsViewHistory => 'View history';

  @override
  String get recentsViewTypeAll => 'All';

  @override
  String get recentsViewTypeGrouped => 'Grouped';

  @override
  String get recentsViewTypeHistory => 'History';

  @override
  String get recentsViewTypeUpdates => 'Updates';

  @override
  String get recentsWatched => 'Watched';

  @override
  String recentsWeekdayShort(String weekday) {
    String _temp0 = intl.Intl.selectLogic(weekday, {
      'monday': 'Mon',
      'tuesday': 'Tue',
      'wednesday': 'Wed',
      'thursday': 'Thu',
      'friday': 'Fri',
      'saturday': 'Sat',
      'sunday': 'Sun',
      'other': '$weekday',
    });
    return '$_temp0';
  }

  @override
  String recentsWeeksAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count weeks ago',
      one: '1 week ago',
    );
    return '$_temp0';
  }

  @override
  String recentsWhatsNewMany(String chapters, int count, String named) {
    return '$chapters across $count series: $named.';
  }

  @override
  String get recentsWhatsNewNone =>
      'No new chapters waiting from the last library update.';

  @override
  String recentsWhatsNewOne(String chapters, String named) {
    return '$chapters: $named.';
  }

  @override
  String recentsYearsAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count years ago',
      one: '1 year ago',
    );
    return '$_temp0';
  }

  @override
  String get recentsYesterday => 'Yesterday';

  @override
  String get serversAccessDenied => 'This account is not allowed to open that';

  @override
  String get serversAccessKey => 'Access key';

  @override
  String get serversAccessKeyPlaceholder => 'Shown under the QR code';

  @override
  String get serversAccountDisabled => 'That account is disabled on the server';

  @override
  String get serversAddARepository => 'Add a repository';

  @override
  String get serversAddRepository => 'Add repository';

  @override
  String get serversAddServer => 'Add server';

  @override
  String get serversAddSharedFolder => 'Add shared folder';

  @override
  String get serversAddToLibrary => 'Add to library';

  @override
  String get serversAddons => 'Add-ons';

  @override
  String serversAddonsIn(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count extensions in Movies & TV and Anime',
      one: '1 extension in Movies & TV and Anime',
    );
    return '$_temp0';
  }

  @override
  String serversAddonsNote(String name) {
    return 'These add-ons come from $name and are managed there. They appear in Movies & TV and Anime like any other.';
  }

  @override
  String get serversAddress => 'Address';

  @override
  String serversAnsweredCode(String code) {
    return 'The server answered $code';
  }

  @override
  String get serversAvailable => 'Available';

  @override
  String get serversBadAddress => 'That doesn\'t look like a server address';

  @override
  String get serversBadHandshake => 'The server answered the handshake badly';

  @override
  String get serversBadRead => 'The server sent a bad read answer';

  @override
  String get serversBadShareAddress =>
      'That doesn\'t look like a share address';

  @override
  String serversBytes(int count) {
    return '$count bytes';
  }

  @override
  String get serversCameraUnavailable => 'Camera not available';

  @override
  String serversCantReach(String host, String error) {
    return 'Can\'t reach $host: $error';
  }

  @override
  String get serversCantReachShort => 'Can\'t reach';

  @override
  String serversCardLabel(String name, String kind, String status) {
    return '$name, $kind, $status';
  }

  @override
  String serversCast(String names) {
    return 'Cast: $names';
  }

  @override
  String get serversChooseVersion => 'Choose a version';

  @override
  String serversCloudStreamExtensions(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count CloudStream extensions',
      one: '1 CloudStream extension',
    );
    return '$_temp0';
  }

  @override
  String get serversCloudStreamExtensionsTitle => 'CloudStream extensions';

  @override
  String get serversCloudStreamRepo => 'CloudStream repository';

  @override
  String get serversCloudStreamSection => 'CLOUDSTREAM EXTENSIONS';

  @override
  String get serversConnect => 'Connect';

  @override
  String get serversConnectSuwayomi => 'Connect a Suwayomi server';

  @override
  String get serversConnectYorin => 'Connect a Yorin server';

  @override
  String get serversConnected => 'Connected';

  @override
  String serversConnectedTo(String name, String version) {
    return 'Connected to $name $version';
  }

  @override
  String get serversConnectionClosed => 'The connection closed';

  @override
  String serversConnectionDropped(String error) {
    return 'The connection dropped: $error';
  }

  @override
  String get serversContinueWatching => 'Continue watching';

  @override
  String get serversCouldntFindAddress => 'Couldn\'t find its address';

  @override
  String serversCouldntFindNamed(String name) {
    return 'Couldn\'t find $name\'s address. Type it in below.';
  }

  @override
  String serversCouldntLoad(String name) {
    return 'Couldn\'t load $name';
  }

  @override
  String get serversCouldntPlay => 'Couldn\'t play this';

  @override
  String get serversCouldntPlayFile => 'Couldn\'t play this file';

  @override
  String get serversCouldntRemoveRepo => 'Couldn\'t remove the repository';

  @override
  String serversDialect(String dialect) {
    return 'The server wants SMB dialect $dialect, which this app does not speak';
  }

  @override
  String serversDidntAnswer(String host) {
    return '$host didn\'t answer';
  }

  @override
  String get serversDirectStream => 'Direct stream';

  @override
  String serversDirectedBy(String name) {
    return 'Directed by $name';
  }

  @override
  String get serversEngineDownloading => 'Downloading';

  @override
  String serversEngineDownloadingSize(String size) {
    return 'Downloading ($size)';
  }

  @override
  String get serversEngineFailed => 'Failed';

  @override
  String serversEngineFailedError(String error) {
    return 'Failed: $error';
  }

  @override
  String get serversEngineRunning => 'Running';

  @override
  String get serversEngineStarting => 'Starting';

  @override
  String get serversEngineUnknown => 'Unknown';

  @override
  String serversEpisodeNumber(String number) {
    return 'Episode $number';
  }

  @override
  String get serversEpisodes => 'Episodes';

  @override
  String serversExampleAddresses(String a, String b) {
    return 'For example $a or $b.';
  }

  @override
  String serversExampleSuwayomi(String a, String b) {
    return 'For example $a or $b. Username and password only if the server has Basic auth on.';
  }

  @override
  String get serversExtensions => 'Extensions';

  @override
  String serversExtensionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count extensions',
      one: '1 extension',
    );
    return '$_temp0';
  }

  @override
  String get serversFilterAll => 'All';

  @override
  String get serversFilterSources => 'Sources & add-ons';

  @override
  String get serversFolderAddress => 'Folder address';

  @override
  String get serversFolderGone => 'This folder isn\'t on the server any more';

  @override
  String get serversFoundOnNetwork => 'FOUND ON YOUR NETWORK';

  @override
  String serversFromKind(String kind) {
    return 'From $kind';
  }

  @override
  String get serversHome => 'Home';

  @override
  String serversHoursMinutes(int hours, int minutes) {
    return '$hours h $minutes min';
  }

  @override
  String get serversHowToSetUp => 'How to set it up';

  @override
  String serversHttpStatus(int status) {
    return 'The server answered HTTP $status';
  }

  @override
  String get serversInstall => 'Install';

  @override
  String get serversInstalled => 'Installed';

  @override
  String serversInstalledCount(int count) {
    return '$count installed';
  }

  @override
  String get serversIntroJellyfin =>
      'Sign in to your Jellyfin or Emby server. Emby works too, with the same details.';

  @override
  String get serversIntroSmb =>
      'A Windows (SMB) shared folder on your NAS or computer. Its password stays in the secure store.';

  @override
  String get serversIntroWebdav =>
      'A WebDAV shared folder on your NAS or computer. Its password stays in the secure store.';

  @override
  String get serversJellyfinEmpty =>
      'Watch the movies and shows on your own Jellyfin or Emby server.';

  @override
  String get serversJellyfinNote =>
      'Yorin talks only to your server. Your password isn\'t stored; the sign-in token stays in the secure store.';

  @override
  String get serversLooking => 'Looking…';

  @override
  String get serversManageOnServer => 'Manage on the server';

  @override
  String get serversMaxBitrate => 'Max bitrate';

  @override
  String get serversMihonSection => 'MIHON EXTENSIONS · THROUGH SUWAYOMI';

  @override
  String serversMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String get serversModeAuto => 'Auto';

  @override
  String get serversModeDirectPreferred => 'Direct stream preferred';

  @override
  String get serversModeOriginalOnly => 'Original only';

  @override
  String get serversModeTranscode => 'Transcode';

  @override
  String get serversMore => 'More';

  @override
  String serversMoviesCount(int count, String formatted) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$formatted movies',
      one: '$formatted movie',
    );
    return '$_temp0';
  }

  @override
  String get serversNameOptional => 'Name (optional)';

  @override
  String serversNamesAndMore(String names, int count) {
    return '$names and $count more';
  }

  @override
  String get serversNextUp => 'Next up';

  @override
  String get serversNoAddons =>
      'No add-ons yet. Install a CloudStream extension on the server\'s page.';

  @override
  String get serversNoExtensions =>
      'The server lists no extensions. Add an extension repository in its web page (Settings › Browse).';

  @override
  String serversNoFileFor(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'episode': 'The server has no file to play for this episode.',
      'other': 'The server has no file to play for this title.',
    });
    return '$_temp0';
  }

  @override
  String get serversNoFolderItems => 'No folders or videos here.';

  @override
  String get serversNoRepos =>
      'This server has no repositories yet. Add one on its page.';

  @override
  String get serversNoShare => 'The server has no share with that name';

  @override
  String get serversNoSources =>
      'No sources on this server yet. Install an extension under Extensions.';

  @override
  String get serversNoStream => 'This file has no stream.';

  @override
  String get serversNoWebdav => 'No WebDAV share at this address';

  @override
  String get serversNoneForSection =>
      'Its libraries have none for this section.';

  @override
  String serversNoneOn(String section, String name) {
    String _temp0 = intl.Intl.selectLogic(section, {
      'moviesAndShows': 'No movies or shows on $name',
      'movies': 'No movies on $name',
      'shows': 'No shows on $name',
      'other': 'No anime on $name',
    });
    return '$_temp0';
  }

  @override
  String get serversNotAServer => 'No Jellyfin or Emby server at this address';

  @override
  String get serversNotFound => 'The server doesn\'t have this';

  @override
  String get serversNotRepoLink =>
      'That isn\'t a Mihon or CloudStream repository link.';

  @override
  String get serversNotRunning => 'Not running';

  @override
  String get serversNotTvCode => 'That isn\'t a Yorin TV code.';

  @override
  String get serversNothingHereText =>
      'Movies and shows from this server\'s libraries show up here.';

  @override
  String get serversNothingHereYet => 'Nothing here yet';

  @override
  String serversNothingMatches(String name) {
    return 'Nothing on $name matches.';
  }

  @override
  String serversNothingMatchesQuery(String query) {
    return 'Nothing here matches “$query”.';
  }

  @override
  String get serversObsolete => 'Obsolete';

  @override
  String get serversOpen => 'Open';

  @override
  String serversOpenName(String name) {
    return 'Open $name';
  }

  @override
  String get serversOpenWebPage => 'Open the server\'s web page';

  @override
  String get serversOrEnterAddress => 'OR ENTER ITS ADDRESS';

  @override
  String get serversOriginal => 'Original';

  @override
  String get serversOtherTitles => 'Use for other titles';

  @override
  String get serversOtherTitlesFooter =>
      'Also look for streams for films and series from search and other sources. Uses more data and battery.';

  @override
  String get serversPairingBadPort =>
      'The port isn\'t right. Yorin servers use 4610 unless changed.';

  @override
  String get serversPairingBadScheme => 'Use an http or https address.';

  @override
  String get serversPairingBadToken =>
      'The access key isn\'t right. It is 43 letters and numbers.';

  @override
  String get serversPairingBadUrl =>
      'That doesn\'t look like a server address.';

  @override
  String get serversPairingEmpty => 'Enter the server\'s address.';

  @override
  String get serversPairingMissingToken => 'The link has no access key.';

  @override
  String get serversPairingMissingUrl => 'The link has no server address.';

  @override
  String get serversPairingNotServerLink =>
      'That link isn\'t a Yorin server link.';

  @override
  String get serversPassword => 'Password';

  @override
  String get serversPasswordMissing => 'Password missing · add it again';

  @override
  String get serversPasteAnywhere =>
      'Paste a Mihon or CloudStream repository link anywhere in Yorin and it\'s added to this server.';

  @override
  String get serversPasteIntoAddress =>
      'Paste the server\'s link into Address instead.';

  @override
  String get serversPasteLink => 'Paste the code\'s link';

  @override
  String get serversPasteRepoLink =>
      'Paste a Mihon or CloudStream repository link.';

  @override
  String get serversPaused => 'Paused';

  @override
  String get serversPlay => 'Play';

  @override
  String get serversPlayMode => 'Play mode';

  @override
  String get serversPlayback => 'Playback';

  @override
  String get serversReasonAudio => 'Audio codec isn\'t supported';

  @override
  String get serversReasonBitrate => 'File is above the bitrate limit';

  @override
  String get serversReasonContainer => 'File format isn\'t supported';

  @override
  String get serversReasonSubtitle => 'Subtitle format isn\'t supported';

  @override
  String get serversReasonVideo => 'Video codec isn\'t supported';

  @override
  String serversRecentlyAddedIn(String library) {
    return 'Recently added in $library';
  }

  @override
  String get serversRefresh => 'Refresh';

  @override
  String get serversRemoveMessage => 'Titles in your library stay.';

  @override
  String get serversRemoveRepoMessage =>
      'Its installed extensions are removed too, and so are their sources in Browse.';

  @override
  String get serversRemoveRepository => 'Remove repository';

  @override
  String get serversRemoveServer => 'Remove server';

  @override
  String get serversRemoveSuwayomiMessage =>
      'Its sources leave your lists. Manga in your library stay; they update again once you add the server back, or migrate them to another source.';

  @override
  String serversRemoveTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String get serversRemoveYorinMessage =>
      'Its sources and add-ons leave your lists. Titles in your library stay; they show as missing until you connect again.';

  @override
  String serversRepoCounts(int count, int installed) {
    return '$count extensions · $installed installed';
  }

  @override
  String get serversRepoGone =>
      'This repository isn\'t on the server any more. Add it again from Browse.';

  @override
  String get serversReposAndExtensions => 'Repositories and extensions';

  @override
  String get serversReposSection => 'REPOSITORIES ON THIS SERVER';

  @override
  String get serversRepository => 'Repository';

  @override
  String get serversRepositoryLink => 'Repository link';

  @override
  String get serversResume => 'Resume';

  @override
  String get serversRetry => 'Retry';

  @override
  String serversRunOn(String name) {
    return 'Extensions run on $name.';
  }

  @override
  String get serversRunOnIphone =>
      'Extensions run on this iPhone (beta). Installing can take up to a minute.';

  @override
  String get serversScanAgain => 'Scan again';

  @override
  String get serversScanQr => 'Scan QR code';

  @override
  String get serversScanQrSubtitle =>
      'From Settings › Yorin server on your computer';

  @override
  String get serversSearchExtensions => 'Search extensions';

  @override
  String get serversSearchFolder => 'Search this folder';

  @override
  String serversSearchName(String name) {
    return 'Search $name';
  }

  @override
  String get serversSearching => 'Searching…';

  @override
  String serversSeason(int number) {
    return 'Season $number';
  }

  @override
  String get serversSend => 'Send';

  @override
  String get serversSendAddons => 'Stremio add-ons';

  @override
  String get serversSendLibrary => 'Library & progress';

  @override
  String get serversSendMangaSources => 'Manga sources';

  @override
  String get serversSendMediaSources => 'Anime & video sources';

  @override
  String serversSendTo(String host) {
    return 'Send to $host';
  }

  @override
  String get serversSendToTv => 'Send to TV';

  @override
  String get serversSendTrackers => 'Tracker logins';

  @override
  String get serversSending => 'Sending…';

  @override
  String get serversSendingUnavailable =>
      'Sending isn\'t available in this build.';

  @override
  String get serversSent => 'Sent. Finish on the TV.';

  @override
  String get serversServer => 'Server';

  @override
  String get serversServerAddress => 'Server address';

  @override
  String get serversServerRemoved =>
      'This server was removed. Add it again in Sources › Your servers & folders.';

  @override
  String serversSharePasswordMissing(String name) {
    return 'Add $name again in Sources › Your servers & folders: its password is gone.';
  }

  @override
  String get serversShareRemoved =>
      'This shared folder was removed. Add it again in Sources › Your servers & folders.';

  @override
  String get serversSharedFolder => 'Shared folder';

  @override
  String get serversSharedFolders => 'Shared folders';

  @override
  String get serversSharesEmpty =>
      'Play the videos in a WebDAV or SMB shared folder on your NAS or computer.';

  @override
  String get serversSharesNote =>
      'Yorin talks only to your share. Its password stays in the secure store.';

  @override
  String get serversShortMessage => 'The server sent a short message';

  @override
  String serversShowsCount(int count, String formatted) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$formatted shows',
      one: '$formatted show',
    );
    return '$_temp0';
  }

  @override
  String get serversSignIn => 'Sign in';

  @override
  String serversSignInAgain(String name) {
    return 'Sign in to $name again in Sources › Your servers & folders.';
  }

  @override
  String get serversSignedIn => 'Signed in';

  @override
  String get serversSignedOutAddAgain => 'Signed out · add it again to sign in';

  @override
  String get serversSignedOutAgain => 'Signed out — sign in again';

  @override
  String get serversSmb1 =>
      'The server answered with SMB1, which this app does not speak';

  @override
  String get serversSmbBadSignIn =>
      'The server\'s sign-in answer wasn\'t understood';

  @override
  String get serversSmbUnavailable =>
      'SMB shares aren\'t available in this build yet. Use a WebDAV share, or add the SMB plugin.';

  @override
  String get serversSources => 'Sources';

  @override
  String serversSourcesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources',
      one: '1 source',
    );
    return '$_temp0';
  }

  @override
  String serversSourcesInManga(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources in Manga',
      one: '1 source in Manga',
    );
    return '$_temp0';
  }

  @override
  String get serversStateConnected => 'Connected';

  @override
  String get serversStateDifferentServer =>
      'A different server answers at this address.';

  @override
  String get serversStateEngineOff =>
      'The server\'s engines are off. Turn one on in Settings › Yorin server on the computer.';

  @override
  String get serversStateNeedsToken =>
      'Enter the access key shown under the QR code.';

  @override
  String get serversStateNotYorinServer =>
      'That address isn\'t a Yorin server.';

  @override
  String get serversStateServerError =>
      'The server ran into a problem. Try again in a moment.';

  @override
  String get serversStateStarting =>
      'The server is still starting. Try again in a moment.';

  @override
  String get serversStateUnreachable =>
      'Can\'t reach the server. Check the address, and that it\'s on and on this network.';

  @override
  String get serversStateUpdateYorin =>
      'This server is newer than your Yorin. Update Yorin to connect.';

  @override
  String get serversStateWrongToken => 'That access key isn\'t right.';

  @override
  String get serversStayInYorin =>
      'Its sources and add-ons stay in Yorin and work again when it answers.';

  @override
  String serversSubtitlesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count subtitles',
      one: '1 subtitle',
    );
    return '$_temp0';
  }

  @override
  String get serversSuwayomiExplainer =>
      'Android extensions can\'t run on iPhone directly, so they run on a Suwayomi server you host.';

  @override
  String get serversSuwayomiHeader => 'Suwayomi (manga)';

  @override
  String get serversSuwayomiNote =>
      'Yorin talks only to your server. Its password stays in the secure store.';

  @override
  String get serversSuwayomiTitlesNote =>
      'Titles you add from these sources go into your manga library and update like any other.';

  @override
  String get serversTestConnection => 'Test connection';

  @override
  String get serversTheServer => 'the server';

  @override
  String get serversThisRepository => 'this repository';

  @override
  String get serversThisServer => 'this server';

  @override
  String get serversTitlesStay =>
      'Titles stay in your library. They show as missing until you connect again.';

  @override
  String serversTransferFailed(String error) {
    return 'Transfer failed: $error';
  }

  @override
  String get serversTryAgain => 'Try again';

  @override
  String get serversTurnOnHelp =>
      'Turn it on in Yorin on your computer: Settings › Yorin server › Share on my network. Your phone and the computer need the same Wi-Fi.';

  @override
  String serversTvCantReach(String error) {
    return 'Can\'t reach the TV: $error';
  }

  @override
  String get serversTvFooterBackup =>
      'Your library, progress and categories go as a full backup, merged into the TV\'s.';

  @override
  String get serversTvFooterMal =>
      'MyAnimeList\'s login is tied to this app, so log in to it again on the TV.';

  @override
  String get serversTvFooterSources =>
      'Manga sources come over when an Android extension has the same source; the TV asks to install each.';

  @override
  String get serversTvNoAnswer =>
      'The TV didn\'t answer. Check that both are on the same network.';

  @override
  String serversTvRefused(int status) {
    return 'The TV refused the transfer ($status). Open a new code on the TV.';
  }

  @override
  String get serversTvScanFooter =>
      'On the TV: Yorin › Settings › Transfer from phone, then scan its code. Phone and TV must be on the same network.';

  @override
  String serversUpToDateVersion(String version) {
    return ' · server $version, up to date';
  }

  @override
  String get serversUpdate => 'Update';

  @override
  String get serversUpdates => 'Updates';

  @override
  String serversUpdatesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count updates',
      one: '1 update',
    );
    return '$_temp0';
  }

  @override
  String get serversUsername => 'Username';

  @override
  String get serversUsernameOptional => 'Username (optional)';

  @override
  String get serversWrongLogin =>
      'Wrong username or password, or you were signed out on the server';

  @override
  String get serversWrongPassword => 'Wrong username or password';

  @override
  String get serversYorinIntro =>
      'A Yorin server runs Mihon and CloudStream extensions for this phone. Its sources and add-ons appear here like any other.';

  @override
  String get serversYorinServer => 'Yorin server';

  @override
  String serversYorinServerAt(String location) {
    return 'Yorin server · $location';
  }

  @override
  String get serversYorinServerPage => 'Yorin server page';

  @override
  String get serversYorinServers => 'Yorin servers';

  @override
  String get serversYourServers => 'Your servers';

  @override
  String get serversYourServersFolders => 'Your servers & folders';

  @override
  String get settingsAboutFooter =>
      'A personal iOS port of TachiyomiJ2K. Not affiliated with Tachiyomi, Mihon, TachiyomiJ2K, Keiyoushi or Aidoku.';

  @override
  String get settingsAboutReportNightlyBug => 'Report a nightly bug';

  @override
  String get settingsAboutShowWelcomeAgain => 'Show welcome screens again';

  @override
  String get settingsAboutSourceCode => 'Source code';

  @override
  String settingsAboutVersion(String version) {
    return 'Version $version';
  }

  @override
  String get settingsAboutWhatsNew => 'What\'s new';

  @override
  String get settingsAccountNotSignedIn => 'Not signed in';

  @override
  String get settingsAdvancedAutoClearChapterCache =>
      'Clear chapter cache on app launch';

  @override
  String get settingsAdvancedBatteryDone =>
      'Battery optimization is already off for Yorin';

  @override
  String get settingsAdvancedBatteryMissing =>
      'This device has no battery optimization setting';

  @override
  String get settingsAdvancedBatterySubtitle =>
      'Helps with background library updates and backups';

  @override
  String get settingsAdvancedBatteryTitle => 'Disable battery optimization';

  @override
  String settingsAdvancedChapterCacheCleared(int count) {
    return 'Cache cleared, $count files deleted';
  }

  @override
  String get settingsAdvancedChapterCacheError =>
      'Error occurred while clearing';

  @override
  String settingsAdvancedChapterCacheUsed(String size) {
    return 'Used: $size';
  }

  @override
  String get settingsAdvancedClear => 'Clear';

  @override
  String get settingsAdvancedClearChapterCache => 'Clear chapter cache';

  @override
  String get settingsAdvancedClearCookies => 'Clear cookies';

  @override
  String get settingsAdvancedClearCoverCache => 'Clear cover cache';

  @override
  String get settingsAdvancedClearDatabase => 'Clear database';

  @override
  String get settingsAdvancedClearWebView => 'Clear WebView data';

  @override
  String get settingsAdvancedCookiesCleared => 'Cookies cleared';

  @override
  String get settingsAdvancedCoverCacheCleared => 'Cover cache cleared.';

  @override
  String get settingsAdvancedDataHeader => 'Data';

  @override
  String get settingsAdvancedDebugging => 'Debugging';

  @override
  String get settingsAdvancedDebuggingFooter =>
      'FPS, UI and raster times and slow frames, drawn over every screen. Off costs nothing.';

  @override
  String get settingsAdvancedDoh => 'DNS over HTTPS';

  @override
  String get settingsAdvancedDohDisabled => 'Disabled';

  @override
  String get settingsAdvancedExtensionsHeader => 'Extensions';

  @override
  String get settingsAdvancedFooter =>
      'Clearing the database removes manga that are not in your library and have no reading history.';

  @override
  String get settingsAdvancedInstaller => 'Installer';

  @override
  String get settingsAdvancedInstallerLegacy => 'Legacy';

  @override
  String get settingsAdvancedInstallerPrivate => 'Private';

  @override
  String get settingsAdvancedLibraryHeader => 'Library';

  @override
  String get settingsAdvancedManageNotifications => 'Manage notifications';

  @override
  String get settingsAdvancedManageNotificationsMissing =>
      'No settings screen for notifications was found';

  @override
  String get settingsAdvancedNetwork => 'Network';

  @override
  String get settingsAdvancedNetworkFooter =>
      'DNS over HTTPS and the user agent apply to source requests. Logs go to the system log; redaction hides cookies and authorisation headers in them.';

  @override
  String get settingsAdvancedOnboardingGuide => 'Onboarding guide';

  @override
  String get settingsAdvancedRedactHeaders => 'Redact sensitive headers';

  @override
  String get settingsAdvancedReindexDownloads => 'Reindex downloads';

  @override
  String get settingsAdvancedReindexDownloadsSubtitle =>
      'Force app to recheck downloaded chapters';

  @override
  String get settingsAdvancedReindexing => 'Recreating download index';

  @override
  String settingsAdvancedRemovedManga(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Removed $count manga.',
    );
    return '$_temp0';
  }

  @override
  String get settingsAdvancedResetReaderFlags =>
      'Reset per-series reader settings';

  @override
  String get settingsAdvancedResetReaderFlagsDone =>
      'All reader settings reset';

  @override
  String get settingsAdvancedResetReaderFlagsError =>
      'Couldn\'t reset reader settings';

  @override
  String get settingsAdvancedResetReaderFlagsSubtitle =>
      'Resets reading mode and orientation of all series';

  @override
  String get settingsAdvancedRevokeTrust => 'Revoke trusted unknown extensions';

  @override
  String get settingsAdvancedShowFps => 'Show FPS';

  @override
  String get settingsAdvancedShowPerfGraphs => 'Show performance graphs';

  @override
  String get settingsAdvancedUpdateTitles =>
      'Update library titles to match source';

  @override
  String get settingsAdvancedUpdateTitlesSubtitle =>
      'Warning: if a series is renamed, it will be removed from the download queue (if present).';

  @override
  String get settingsAdvancedUserAgent => 'Default user agent';

  @override
  String get settingsAdvancedUserAgentBuiltIn => 'Built in';

  @override
  String get settingsAdvancedUserAgentReset => 'Reset';

  @override
  String get settingsAdvancedVerboseLogging => 'Verbose logging';

  @override
  String get settingsAdvancedWebViewCleared => 'WebView data cleared';

  @override
  String get settingsAdvancedWebViewError => 'Error occurred while clearing';

  @override
  String get settingsAppIcon => 'App icon';

  @override
  String get settingsAppIconBlue => 'Blue';

  @override
  String get settingsAppIconClassic => 'Classic';

  @override
  String settingsAppIconLabel(String name) {
    return '$name app icon';
  }

  @override
  String get settingsAppIconLight => 'Light';

  @override
  String get settingsAppearanceDark => 'Dark';

  @override
  String get settingsAppearanceDarkTheme => 'Dark theme';

  @override
  String get settingsAppearanceDarkThemeFooter =>
      'Pure black saves battery on OLED screens.';

  @override
  String get settingsAppearanceFollowSystem => 'Follow system';

  @override
  String get settingsAppearanceGlassEffects => 'Glass effects';

  @override
  String get settingsAppearanceGlassEffectsFooter =>
      'Frosted blur behind bars and menus. Off is smoother on slower phones.';

  @override
  String get settingsAppearanceGlassOff => 'When off';

  @override
  String get settingsAppearanceGlassOffSolid => 'Solid';

  @override
  String get settingsAppearanceGlassOffTransparent => 'Transparent';

  @override
  String get settingsAppearanceLight => 'Light';

  @override
  String get settingsAppearanceLightTheme => 'Light theme';

  @override
  String get settingsAppearancePureBlack => 'Pure black dark mode';

  @override
  String get settingsAppearanceTabBar => 'Tab bar';

  @override
  String get settingsAppearanceTabBarFooter =>
      'Floating is an experiment: glass tabs with a mode button beside them. Dock is one glass capsule with the mode orb in it: tap it for the menu, swipe it to change mode. The tabs draw in to their icons while you scroll down. Tab icons: iOS shows the filled symbols of the iPhone app, Outlined their outlines.';

  @override
  String get settingsAppearanceTabIcons => 'Tab icons';

  @override
  String get settingsAppearanceTabletAlways => 'Always';

  @override
  String get settingsAppearanceTabletAutomatic => 'Automatic';

  @override
  String get settingsAppearanceTabletLandscape => 'Landscape';

  @override
  String get settingsAppearanceTabletNever => 'Never';

  @override
  String get settingsAppearanceTabletUi => 'Tablet UI';

  @override
  String get settingsAppearanceTitlePagesFooter =>
      'The button bar, the top right and the ⋯ menu of the manga, anime, movie and book pages.';

  @override
  String get settingsBookSources => 'Book sources';

  @override
  String get settingsBrowseAllowedWarnings => 'Allowed content warnings';

  @override
  String get settingsBrowseApplyWarningsToInstalled =>
      'Also apply to installed extensions';

  @override
  String get settingsBrowseApplyWarningsToInstalledSubtitle =>
      'When off, extensions you already installed keep loading and updating regardless of their warning';

  @override
  String get settingsBrowseCardCover => 'Cover';

  @override
  String get settingsBrowseCardCoverTitle => 'Cover + title';

  @override
  String get settingsBrowseCardWide => 'Wide';

  @override
  String get settingsBrowseCoverCompact => 'Compact';

  @override
  String get settingsBrowseCoverLarge => 'Large';

  @override
  String get settingsBrowseCoverRegular => 'Regular';

  @override
  String get settingsBrowseDisplayHeader => 'Display';

  @override
  String get settingsBrowseEveryTypeTabs => 'Show every type as tabs';

  @override
  String get settingsBrowseEveryTypeTabsSubtitle =>
      'Manga, Anime, Movies & TV and Books together';

  @override
  String get settingsBrowseExternalSource => 'External';

  @override
  String get settingsBrowseGetMore => 'Get more below your sources';

  @override
  String get settingsBrowseGetMoreSubtitle =>
      'Install from each repository right in Browse';

  @override
  String get settingsBrowseGlobalSearch => 'Global search';

  @override
  String get settingsBrowseHiddenSources => 'Hidden sources';

  @override
  String settingsBrowseLatestOn(String source) {
    return 'Latest on $source';
  }

  @override
  String get settingsBrowseManageSources => 'Manage sources';

  @override
  String get settingsBrowseManageSourcesSubtitle =>
      'Repositories, add-ons, servers, languages';

  @override
  String get settingsBrowseModern => 'Modern';

  @override
  String get settingsBrowseModernSummary =>
      'Shelves of covers from your sources, a featured carousel and search up top.';

  @override
  String get settingsBrowseOnlyPinned => 'Only search pinned sources';

  @override
  String get settingsBrowseShelfAllAddons => 'All add-ons';

  @override
  String get settingsBrowseShelfAllSources => 'All sources';

  @override
  String get settingsBrowseShelfBecauseYouWatched => 'Because you watched';

  @override
  String get settingsBrowseShelfContinueReading => 'Continue reading';

  @override
  String get settingsBrowseShelfContinueWatching => 'Continue watching';

  @override
  String get settingsBrowseShelfGenres => 'Genres';

  @override
  String get settingsBrowseShelfPinnedSources => 'Pinned sources';

  @override
  String get settingsBrowseShelfPopular => 'Popular';

  @override
  String get settingsBrowseShelfRecommended => 'Recommended for you';

  @override
  String get settingsBrowseShelfSchedule => 'Schedule';

  @override
  String get settingsBrowseShelfThisSeason => 'This season';

  @override
  String get settingsBrowseShelfTopRated => 'Top rated';

  @override
  String get settingsBrowseShelfTrending => 'Trending now';

  @override
  String get settingsBrowseShelfYourAddons => 'Your add-ons';

  @override
  String get settingsBrowseShowSource => 'Show';

  @override
  String get settingsBrowseSourcesAsList => 'Show sources as a list';

  @override
  String get settingsBrowseSourcesInBrowse => 'Sources in Browse';

  @override
  String get settingsBrowseSourcesInBrowseFooter =>
      'Off: Browse shows the sources of the mode you are in. To add anime sources, switch to Anime.';

  @override
  String get settingsBrowseStyle => 'Browse style';

  @override
  String get settingsBrowseStyleFooter =>
      'Traditional opens on your sources. Modern opens on Discover, with Sources next to it.';

  @override
  String get settingsBrowseTraditional => 'Traditional';

  @override
  String get settingsBrowseTraditionalSummary =>
      'Your sources in a list, grouped by language.';

  @override
  String get settingsBrowseWarningMixed => 'Mixed';

  @override
  String get settingsBrowseWarningNsfw => '18+';

  @override
  String get settingsBrowseWarningSafe => 'Safe';

  @override
  String get settingsBrowseWarningsInfo =>
      'Installed extensions that aren\'t loaded stay listed without their sources; ones you haven\'t installed are hidden. This does not prevent unofficial or potentially incorrectly flagged extensions from surfacing 18+ content within the app.';

  @override
  String get settingsCategories => 'Categories';

  @override
  String get settingsCategoriesAll => 'All';

  @override
  String get settingsCategoriesDeleteMessage =>
      'The series in it stay in your library.';

  @override
  String settingsCategoriesDeleteTitle(String name) {
    return 'Delete $name?';
  }

  @override
  String get settingsCategoriesExcluded => 'Excluded';

  @override
  String get settingsCategoriesFooter =>
      'Rename or delete with the buttons. Hold and drag to reorder. Switched-off categories don\'t show in the library on this device; their series stay in them.';

  @override
  String get settingsCategoriesIncluded => 'Included';

  @override
  String get settingsCategoriesNewPlaceholder => 'New category';

  @override
  String settingsCategoriesNot(String names) {
    return 'not $names';
  }

  @override
  String get settingsCategoriesNotChosen => 'Not chosen';

  @override
  String get settingsCategoriesRename => 'Rename';

  @override
  String get settingsCategoriesRenameTitle => 'Rename category';

  @override
  String get settingsCategoriesToUpdateFooter =>
      'A library update checks series in included categories; excluded ones are never checked, even when a series is also in an included category. Include none to check all categories. Updating a single category from the library ignores these.';

  @override
  String get settingsContributorsCode => 'Code';

  @override
  String get settingsContributorsCore => 'Core team';

  @override
  String get settingsContributorsCoreName => 'Yorin core team';

  @override
  String get settingsContributorsCoreText =>
      'The main app, the server and the website';

  @override
  String get settingsContributorsFooter =>
      'Want to be listed? Send a pull request on GitHub, or an idea on Discord or Reddit.';

  @override
  String get settingsContributorsIdeas => 'Ideas and reports';

  @override
  String get settingsContributorsPlatformOther => 'Other';

  @override
  String settingsContributorsSuggestedBy(String name) {
    return 'Suggested by $name';
  }

  @override
  String get settingsContributorsTitle => 'Contributors';

  @override
  String get settingsCustomizeAdd => 'Add';

  @override
  String settingsCustomizeAddShelf(String name) {
    return 'Add $name shelf';
  }

  @override
  String get settingsCustomizeBrowse => 'Customize Browse';

  @override
  String get settingsCustomizeCards => 'Cards';

  @override
  String get settingsCustomizeCoverSize => 'Cover size';

  @override
  String get settingsCustomizeFeaturedCarousel => 'Featured carousel';

  @override
  String get settingsCustomizeLook => 'Look';

  @override
  String settingsCustomizeLookFooter(String mode) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'manga': 'The carousel shows the first shelf\'s titles over the blurred art. It stays still with Reduce Motion.',
      'anime': 'The carousel shows trending anime over the blurred art. It stays still with Reduce Motion.',
      'moviesTV': 'The carousel shows top rated movies over the blurred art. It stays still with Reduce Motion.',
      'other': 'The carousel shows popular novels over the blurred art. It stays still with Reduce Motion.',
    });
    return '$_temp0';
  }

  @override
  String get settingsCustomizeModeFooter =>
      'Each mode keeps its own Modern layout.';

  @override
  String settingsCustomizePin(String name) {
    return 'Pin $name';
  }

  @override
  String get settingsCustomizePinnedAddons => 'Pinned add-ons';

  @override
  String get settingsCustomizePinnedFooter =>
      'Pinned ones come first in the strip at the top.';

  @override
  String settingsCustomizeRemoveShelf(String name) {
    return 'Remove $name shelf';
  }

  @override
  String get settingsCustomizeResetAction => 'Reset to default';

  @override
  String settingsCustomizeResetFooter(String mode) {
    return 'Puts back the default sections, order and look for $mode. Pins in Manga stay, as Traditional uses them too.';
  }

  @override
  String settingsCustomizeResetTitle(String mode) {
    return 'Reset $mode Browse?';
  }

  @override
  String get settingsCustomizeSectionsFooter =>
      'Drag to reorder. Hidden sections stay off until you switch them back on.';

  @override
  String get settingsCustomizeShelf => 'Shelf';

  @override
  String get settingsCustomizeSourceShelves => 'Source shelves';

  @override
  String get settingsCustomizeSourceShelvesFooter =>
      'Each source with a shelf shows its popular titles; choose Latest from the shelf\'s menu. Pins are shared with Traditional.';

  @override
  String settingsCustomizeUnpin(String name) {
    return 'Unpin $name';
  }

  @override
  String settingsDateAtTime(String date, String time) {
    return '$date at $time';
  }

  @override
  String get settingsDebugInfoClearCrashLog => 'Clear crash log';

  @override
  String get settingsDebugInfoCopy => 'Copy';

  @override
  String get settingsDebugInfoShare => 'Share';

  @override
  String get settingsDebugInfoTitle => 'Debug info';

  @override
  String get settingsDefault => 'Default';

  @override
  String get settingsDefaultCategory => 'Default';

  @override
  String settingsDeleteNamed(String name) {
    return 'Delete $name';
  }

  @override
  String get settingsDiscordAccount => 'Account';

  @override
  String get settingsDiscordAniListButton => 'View on AniList button';

  @override
  String get settingsDiscordConnect => 'Connect Discord';

  @override
  String get settingsDiscordConnectFirst => 'Connect Discord first.';

  @override
  String get settingsDiscordConnected => 'Connected to Discord';

  @override
  String settingsDiscordConnectedAs(String name) {
    return 'Connected as $name';
  }

  @override
  String get settingsDiscordConnecting => 'Connecting to Discord';

  @override
  String get settingsDiscordDidNotConnect => 'Discord did not connect.';

  @override
  String get settingsDiscordDisconnect => 'Disconnect';

  @override
  String get settingsDiscordHideAdult => 'Hide 18+ titles';

  @override
  String get settingsDiscordNotInBuild => 'Not in this build';

  @override
  String settingsDiscordPresenceChapter(String number) {
    return 'Chapter $number';
  }

  @override
  String get settingsDiscordPresenceGetYorin => 'Get Yorin';

  @override
  String settingsDiscordPresencePage(int page) {
    return 'page $page';
  }

  @override
  String settingsDiscordPresencePageOf(int page, int count) {
    return 'page $page/$count';
  }

  @override
  String get settingsDiscordPresencePaused => 'Paused';

  @override
  String settingsDiscordPresenceReading(String title) {
    return 'Reading $title';
  }

  @override
  String get settingsDiscordPresenceReadingBook => 'Reading a book';

  @override
  String get settingsDiscordPresenceReadingManga => 'Reading manga';

  @override
  String get settingsDiscordPresenceViewOnAniList => 'View on AniList';

  @override
  String get settingsDiscordPresenceWatchingAnime => 'Watching anime';

  @override
  String get settingsDiscordPresenceWatchingMovie => 'Watching a movie';

  @override
  String get settingsDiscordPrivacy => 'Privacy';

  @override
  String get settingsDiscordPrivacyFooter =>
      'With titles off, Discord only says \"Watching anime\" or \"Reading manga\". The source, add-on, server or file name is never shared.';

  @override
  String get settingsDiscordShare => 'Share';

  @override
  String get settingsDiscordShareFooter =>
      'Reading stops showing when you leave Yorin. Paused video clears after 10 minutes.';

  @override
  String get settingsDiscordShareVideo => 'Anime and video';

  @override
  String get settingsDiscordShowCovers => 'Show covers';

  @override
  String get settingsDiscordShowOn => 'Show on Discord';

  @override
  String get settingsDiscordShowOnFooter =>
      'Shows what you watch or read in Yorin on your Discord profile. Incognito and Friends never show.';

  @override
  String get settingsDiscordShowTitles => 'Show titles';

  @override
  String get settingsDiscordSignInFailed => 'Sign-in failed';

  @override
  String get settingsDiscordSignInFooter =>
      'Signing in opens Discord in a browser sheet. Yorin only asks to set your activity.';

  @override
  String get settingsDiscordStatus => 'Discord status';

  @override
  String get settingsDiscordUnavailableFooter =>
      'This build of Yorin was made without the Discord Social SDK, so Discord status is off.';

  @override
  String get settingsDownloadManager => 'Download manager';

  @override
  String get settingsDownloadedOnly => 'Downloaded only';

  @override
  String get settingsDownloadedOnlySubtitle =>
      'Filters all entries in your library';

  @override
  String get settingsFriends => 'Friends';

  @override
  String get settingsGeneralDateFormat => 'Date format';

  @override
  String get settingsGeneralDatesHeader => 'Dates';

  @override
  String get settingsGeneralFeedbackHeader => 'Feedback';

  @override
  String get settingsGeneralHaptics => 'Haptics';

  @override
  String get settingsGeneralHapticsSubtitle =>
      'Light taps for actions like marking chapters read';

  @override
  String get settingsGeneralNavigationHeader => 'Navigation';

  @override
  String get settingsGeneralPickUpAgain => 'Pick up again';

  @override
  String get settingsGeneralPickUpAgainSubtitle =>
      'Series left for a month with new chapters, in Recents';

  @override
  String get settingsGeneralSearchTab => 'Search tab';

  @override
  String get settingsGeneralSearchTabSubtitle => 'Global search in the tab bar';

  @override
  String get settingsGeneralStartingScreen => 'Starting screen';

  @override
  String get settingsHelp => 'Help';

  @override
  String get settingsIncognitoMode => 'Incognito mode';

  @override
  String get settingsIncognitoSubtitle => 'Pauses reading history';

  @override
  String get settingsIntervalDaily => 'Daily';

  @override
  String settingsIntervalEveryDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Every $count days',
    );
    return '$_temp0';
  }

  @override
  String settingsIntervalEveryHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Every $count hours',
    );
    return '$_temp0';
  }

  @override
  String get settingsIntervalManual => 'Manual';

  @override
  String get settingsIntervalWeekly => 'Weekly';

  @override
  String get settingsLanguageFooter =>
      'Only languages with translations in this build are listed.';

  @override
  String get settingsLanguageSystem => 'System default';

  @override
  String get settingsLanguageTitle => 'Language';

  @override
  String get settingsLibraryAddingHeader => 'Adding to library';

  @override
  String get settingsLibraryAutomaticUpdates => 'Automatic updates';

  @override
  String get settingsLibraryBadgeHide => 'Hide';

  @override
  String get settingsLibraryBehaviorHeader => 'Behavior';

  @override
  String get settingsLibraryCategoriesToUpdate => 'Categories to update';

  @override
  String get settingsLibraryCategoryHeader => 'Category header';

  @override
  String get settingsLibraryCategoryLayout => 'Category layout';

  @override
  String get settingsLibraryDailyHealthCheck => 'Daily source health check';

  @override
  String settingsLibraryDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String get settingsLibraryDisplayHeader => 'Display';

  @override
  String get settingsLibraryDownloadBadge => 'Download badge';

  @override
  String get settingsLibraryDuplicatesFooter =>
      'Before adding a manga, check the library for an entry with the same name on any source.';

  @override
  String get settingsLibraryEnglishTitles => 'English titles';

  @override
  String get settingsLibraryEnglishTitlesFooter =>
      'Anime and manga show their English name when AniList or MyAnimeList has one.';

  @override
  String get settingsLibraryHeaderScrollAway => 'Scroll away';

  @override
  String get settingsLibraryHeaderStick => 'Stick';

  @override
  String settingsLibraryLastUpdated(String time) {
    return 'Last updated $time.';
  }

  @override
  String get settingsLibraryLayout => 'Layout';

  @override
  String get settingsLibraryMarkStalled => 'Mark stalled series';

  @override
  String get settingsLibraryNeverUpdated => 'Never updated.';

  @override
  String get settingsLibraryNoSections => 'No sections';

  @override
  String get settingsLibraryNotReadFor => 'Not read for';

  @override
  String get settingsLibraryOnlyOnWifi => 'Only on Wi-Fi';

  @override
  String get settingsLibraryReadingTime => 'Reading time on series pages';

  @override
  String get settingsLibraryRefreshDetails => 'Refresh details and covers';

  @override
  String get settingsLibraryScoreAndNotes => 'Score and notes on series pages';

  @override
  String get settingsLibrarySectionAlmostFinished => 'Almost finished';

  @override
  String get settingsLibrarySectionAlmostFinishedInfo =>
      'Series you have read at least 80% of.';

  @override
  String get settingsLibrarySectionCaughtUp => 'Caught up';

  @override
  String get settingsLibrarySectionCaughtUpInfo =>
      'Series where you have read every chapter.';

  @override
  String get settingsLibrarySectionContinueReading => 'Continue reading';

  @override
  String get settingsLibrarySectionContinueReadingInfo =>
      'Series you have started and not finished, most recently read first.';

  @override
  String get settingsLibrarySectionLeague => 'Reading Arena';

  @override
  String get settingsLibrarySectionLeagueInfo =>
      'Where you stand among your friends this week.';

  @override
  String get settingsLibrarySectionNewChapters => 'New chapters waiting';

  @override
  String get settingsLibrarySectionNewChaptersInfo =>
      'Series you started that got chapters since you last read them.';

  @override
  String get settingsLibrarySectionQueue => 'Binge queue';

  @override
  String get settingsLibrarySectionQueueInfo =>
      'Series you lined up to read next, in your order.';

  @override
  String get settingsLibrarySectionSummary => 'Summary';

  @override
  String get settingsLibrarySectionSummaryInfo =>
      'How many series you have and how many chapters are left to read.';

  @override
  String get settingsLibrarySectionUntouched => 'Untouched 30+ days';

  @override
  String get settingsLibrarySectionUntouchedInfo =>
      'Series with chapters left that you haven\'t opened in a month.';

  @override
  String get settingsLibrarySectionUpNext => 'Up next';

  @override
  String get settingsLibrarySectionUpNextInfo =>
      'New chapters of series you read lately, ready to open at the next chapter.';

  @override
  String get settingsLibrarySections => 'Library sections';

  @override
  String get settingsLibrarySectionsFooter =>
      'Drag to reorder. While filters are on, only the summary shows.';

  @override
  String get settingsLibrarySectionsHeader => 'Sections';

  @override
  String get settingsLibrarySectionsPreview => 'Preview';

  @override
  String settingsLibrarySectionsShown(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count shown',
    );
    return '$_temp0';
  }

  @override
  String get settingsLibraryShowNumberOfItems => 'Show number of items';

  @override
  String get settingsLibrarySourceHealthFooter =>
      'Once a day, fetch one library series\' chapters from each source and notify you when a source starts failing or needs a Cloudflare check. Follows \"Only on Wi-Fi\".';

  @override
  String get settingsLibraryStalledFooter =>
      'Series you started but haven\'t read for a while, with chapters still unread, get a small moon badge and a \"Stalled\" filter in the library\'s filter bar.';

  @override
  String get settingsLibraryStalledHeader => 'Stalled series';

  @override
  String get settingsLibrarySuggestions => 'Suggestions on series pages';

  @override
  String get settingsLibrarySuggestionsFooter =>
      'Similar titles from the series\' source and recommendations from AniList, MangaUpdates and MyAnimeList. Nothing is loaded until the section is open.';

  @override
  String get settingsLibrarySuggestionsFromSource => 'From the source';

  @override
  String get settingsLibrarySuggestionsRecommended => 'Recommended';

  @override
  String get settingsLibrarySwipeDisabled => 'Disabled';

  @override
  String get settingsLibrarySwipeLeft => 'Chapter on swipe to left';

  @override
  String get settingsLibrarySwipeRight => 'Chapter on swipe to right';

  @override
  String get settingsLibraryTrackerStatusBadge => 'Tracker status badge';

  @override
  String get settingsLibraryUnreadBadge => 'Unread badge';

  @override
  String get settingsLibraryUnreadCount => 'Unread count';

  @override
  String get settingsLibraryUnreadDot => 'Unread dot';

  @override
  String get settingsLibraryUpNextFooter =>
      'Series count as being read when you read a chapter of them within this time. Series in up next are left out of continue reading.';

  @override
  String get settingsLibraryUpdateCategories => 'Categories';

  @override
  String get settingsLibraryUpdateNow => 'Update library now';

  @override
  String settingsLibraryUpdatesFooter(String platform) {
    String _temp0 = intl.Intl.selectLogic(platform, {
      'ios': 'iOS decides when background updates run; they are reliable only while the app is open.',
      'other': 'The system decides when background updates run; they are reliable only while the app is open.',
    });
    return '$_temp0';
  }

  @override
  String get settingsLibraryUpdatesHeader => 'Updates';

  @override
  String get settingsLibraryWarnDuplicates => 'Warn about duplicates';

  @override
  String get settingsLicensesMihon =>
      'Yorin\'s Android app is based on Mihon (Apache-2.0).';

  @override
  String get settingsLicensesProviderLogos =>
      'Provider logos from Simple Icons, CC0; trademarks belong to their owners.';

  @override
  String get settingsLicensesTitle => 'Open source licences';

  @override
  String get settingsModesAnimeMoviesTv => 'Anime, Movies & TV';

  @override
  String get settingsModesAnimeSubtitle =>
      'Player, subtitles, sources, servers';

  @override
  String get settingsModesBooks => 'Books';

  @override
  String get settingsModesBooksSubtitle => 'Book sources, OPDS';

  @override
  String get settingsModesFooter =>
      'Watch anime and shows, or read books, next to your manga. Pick a mode from the chip.';

  @override
  String get settingsModesFooterSwitches =>
      'Off hides a mode everywhere: the mode switch, Library, Recents, Browse and Search. What you added stays, and comes back when you turn it on. One mode always stays on.';

  @override
  String settingsModesInLibrary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count in library',
    );
    return '$_temp0';
  }

  @override
  String get settingsModesManga => 'Manga';

  @override
  String get settingsModesMangaSubtitle => 'Reader, downloads, sources';

  @override
  String get settingsModesSettingsFooter =>
      'Each section shows while its mode is on.';

  @override
  String get settingsModesTitle => 'Modes';

  @override
  String get settingsNone => 'None';

  @override
  String get settingsNotifyChannelDownloadsInfo =>
      'Finished and failed downloads';

  @override
  String get settingsNotifyChannelEpisodes => 'New episodes';

  @override
  String get settingsNotifyChannelEpisodesInfo =>
      'New episodes of the shows and anime you follow';

  @override
  String get settingsNotifyChannelFriendsInfo => 'Activity from friends';

  @override
  String get settingsNotifyChannelHealthInfo => 'Sources that stopped working';

  @override
  String get settingsNotifyChannelLibrary => 'Library updates';

  @override
  String get settingsNotifyChannelLibraryInfo =>
      'New chapters found by library updates';

  @override
  String get settingsNotifyChannelReminders => 'Episode reminders';

  @override
  String get settingsNotifyChannelRemindersInfo =>
      'Reminders for episodes about to air';

  @override
  String settingsNotifyChaptersDownloaded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters downloaded',
      one: '1 chapter downloaded',
    );
    return '$_temp0';
  }

  @override
  String settingsNotifyDownloadFailed(String title) {
    return 'Download failed: $title';
  }

  @override
  String settingsNotifyEpisodeAndMore(String episode, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$episode · and $count more',
    );
    return '$_temp0';
  }

  @override
  String settingsNotifyEpisodeOut(String number) {
    return 'Episode $number is out';
  }

  @override
  String settingsNotifyNamesAndMore(String names, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$names and $count more',
    );
    return '$_temp0';
  }

  @override
  String settingsNotifyNewEpisodes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new episodes',
      one: '1 new episode',
    );
    return '$_temp0';
  }

  @override
  String get settingsNotifyOpen => 'Open';

  @override
  String get settingsOn => 'On';

  @override
  String settingsRelativeDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days ago',
      one: '1 day ago',
    );
    return '$_temp0';
  }

  @override
  String settingsRelativeHoursAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hours ago',
      one: '1 hour ago',
    );
    return '$_temp0';
  }

  @override
  String settingsRelativeInDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'in $count days',
      one: 'in 1 day',
    );
    return '$_temp0';
  }

  @override
  String settingsRelativeInHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'in $count hours',
      one: 'in 1 hour',
    );
    return '$_temp0';
  }

  @override
  String settingsRelativeInMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'in $count minutes',
      one: 'in 1 minute',
    );
    return '$_temp0';
  }

  @override
  String settingsRelativeInMonths(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'in $count months',
      one: 'in 1 month',
    );
    return '$_temp0';
  }

  @override
  String settingsRelativeInWeeks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'in $count weeks',
      one: 'in 1 week',
    );
    return '$_temp0';
  }

  @override
  String settingsRelativeInYears(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'in $count years',
      one: 'in 1 year',
    );
    return '$_temp0';
  }

  @override
  String settingsRelativeMinutesAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutes ago',
      one: '1 minute ago',
    );
    return '$_temp0';
  }

  @override
  String settingsRelativeMonthsAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count months ago',
      one: '1 month ago',
    );
    return '$_temp0';
  }

  @override
  String get settingsRelativeNow => 'now';

  @override
  String get settingsRelativeTomorrow => 'tomorrow';

  @override
  String settingsRelativeWeeksAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count weeks ago',
      one: '1 week ago',
    );
    return '$_temp0';
  }

  @override
  String settingsRelativeYearsAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count years ago',
      one: '1 year ago',
    );
    return '$_temp0';
  }

  @override
  String get settingsRelativeYesterday => 'yesterday';

  @override
  String get settingsReorder => 'Reorder';

  @override
  String get settingsRestoreDefaults => 'Restore defaults';

  @override
  String get settingsSearchApiToken => 'API token';

  @override
  String get settingsSearchAutoDownloadCategories => 'Auto-download categories';

  @override
  String get settingsSearchBackground => 'Background';

  @override
  String get settingsSearchChapterCountInReader =>
      'Chapter count in the reader';

  @override
  String get settingsSearchChaptersADay => 'Chapters a day';

  @override
  String get settingsSearchCompletedOnTracker =>
      'Completed or dropped on a tracker';

  @override
  String get settingsSearchCreateBackup => 'Create backup';

  @override
  String get settingsSearchDailyGoal => 'Daily goal';

  @override
  String get settingsSearchDailyReadingGoal => 'Daily reading goal';

  @override
  String get settingsSearchDeleteAfterReading => 'Delete after reading';

  @override
  String get settingsSearchDeleteWhenMarkedRead => 'Delete when marked as read';

  @override
  String get settingsSearchDevices => 'Devices';

  @override
  String get settingsSearchDownloadAhead => 'Download ahead';

  @override
  String get settingsSearchDownloadNewChapters => 'Download new chapters';

  @override
  String get settingsSearchExtensionRepos => 'Extension repositories';

  @override
  String get settingsSearchForgotPin => 'Forgot PIN';

  @override
  String get settingsSearchFromMyQueue => 'From my queue';

  @override
  String get settingsSearchHideDefault => 'Hide Default';

  @override
  String get settingsSearchInvertTapping => 'Invert tapping';

  @override
  String get settingsSearchKeepScreenOn => 'Keep screen on';

  @override
  String get settingsSearchLanguages => 'Languages';

  @override
  String get settingsSearchMoviesTv => 'Movies & TV';

  @override
  String get settingsSearchNightMode => 'Night mode';

  @override
  String settingsSearchNoResults(String query) {
    return 'No Results for “$query”';
  }

  @override
  String get settingsSearchNoResultsHint =>
      'Check the spelling or try a new search.';

  @override
  String get settingsSearchNumberOfItems => 'Number of items';

  @override
  String get settingsSearchOnlyWithVpn => 'Only with a VPN';

  @override
  String get settingsSearchPageNumber => 'Page number';

  @override
  String get settingsSearchPin => 'PIN';

  @override
  String get settingsSearchPlaceholder => 'Search settings';

  @override
  String get settingsSearchPreload => 'Preload';

  @override
  String get settingsSearchQueue => 'Queue';

  @override
  String get settingsSearchReadingLock => 'Reading lock';

  @override
  String get settingsSearchReadingMode => 'Reading mode';

  @override
  String get settingsSearchRefreshCovers => 'Refresh covers';

  @override
  String get settingsSearchRestoreBackup => 'Restore backup';

  @override
  String get settingsSearchShowAllCategories => 'Show all categories';

  @override
  String get settingsSearchSidePadding => 'Side padding';

  @override
  String get settingsSearchSkipCompleted => 'Skip completed series';

  @override
  String get settingsSearchSkipUnread => 'Skip series with unread chapters';

  @override
  String get settingsSearchStopWhenGoalMet =>
      'Stop reading when today\'s goal is met';

  @override
  String get settingsSearchStreak => 'Streak';

  @override
  String get settingsSearchSyncAutomatically => 'Sync automatically';

  @override
  String get settingsSearchSyncFolder => 'Sync folder';

  @override
  String get settingsSearchSyncNow => 'Sync now';

  @override
  String get settingsSearchTapZones => 'Tap zones';

  @override
  String get settingsSearchTheme => 'Theme';

  @override
  String get settingsSearchTorrentCache => 'Torrent cache';

  @override
  String get settingsSearchTorrentUpload => 'Torrent upload';

  @override
  String get settingsSearchVersion => 'Version';

  @override
  String get settingsSearchWelcomeScreens => 'Welcome screens';

  @override
  String get settingsSearchWhenIPressPlay => 'When I press Play';

  @override
  String get settingsSectionAbout => 'About';

  @override
  String get settingsSectionAdvanced => 'Advanced';

  @override
  String get settingsSectionAppearance => 'Appearance';

  @override
  String get settingsSectionBrowse => 'Browse';

  @override
  String get settingsSectionDownloads => 'Downloads';

  @override
  String get settingsSectionGeneral => 'General';

  @override
  String get settingsSectionHabits => 'Reading habits';

  @override
  String get settingsSectionLibrary => 'Library';

  @override
  String get settingsSectionReader => 'Reader';

  @override
  String get settingsSectionSecurity => 'Security';

  @override
  String get settingsSectionSync => 'Sync';

  @override
  String get settingsSectionTracking => 'Tracking';

  @override
  String settingsSecurityAfterMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'After $count minutes',
      one: 'After 1 minute',
    );
    return '$_temp0';
  }

  @override
  String get settingsSecurityAlways => 'Always';

  @override
  String get settingsSecurityFooterApple =>
      'Uses Face ID, Touch ID or your passcode.';

  @override
  String get settingsSecurityFooterOther =>
      'Uses your fingerprint, face or screen lock.';

  @override
  String get settingsSecurityHideAppContents => 'Hide app contents';

  @override
  String get settingsSecurityHideFooter =>
      'Hides the library in the app switcher.';

  @override
  String get settingsSecurityInIncognito => 'In incognito mode';

  @override
  String get settingsSecurityLockWhenIdle => 'Lock when idle';

  @override
  String get settingsSecurityNever => 'Never';

  @override
  String get settingsSecurityOnlyOnLaunch => 'Only on launch';

  @override
  String get settingsSecurityRequireUnlock => 'Require unlock';

  @override
  String get settingsSendToTv => 'Send to TV';

  @override
  String get settingsSendToTvSubtitle =>
      'Set up Yorin on an Android TV from this phone';

  @override
  String settingsSizeBytes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count bytes',
    );
    return '$_temp0';
  }

  @override
  String get settingsSmartAddRule => 'Add rule';

  @override
  String get settingsSmartAddRuleHint => 'Add a rule to see what it matches.';

  @override
  String get settingsSmartAllRules => 'All rules';

  @override
  String settingsSmartAnd(String first, String second) {
    return '$first and $second';
  }

  @override
  String settingsSmartAndMore(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'and $count more',
    );
    return '$_temp0';
  }

  @override
  String get settingsSmartAnyRule => 'Any rule';

  @override
  String get settingsSmartCategories => 'Smart categories';

  @override
  String settingsSmartChapters(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
    );
    return '$_temp0';
  }

  @override
  String settingsSmartCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count smart',
    );
    return '$_temp0';
  }

  @override
  String get settingsSmartDelete => 'Delete smart category';

  @override
  String get settingsSmartDescDownloaded => 'downloaded';

  @override
  String get settingsSmartDescFromAnySource => 'from a source';

  @override
  String settingsSmartDescFromSource(String source) {
    return 'from $source';
  }

  @override
  String settingsSmartDescGenreIs(String genre) {
    return 'genre is $genre';
  }

  @override
  String settingsSmartDescGenreIsNot(String genre) {
    return 'genre isn\'t $genre';
  }

  @override
  String get settingsSmartDescHasUnread => 'has unread';

  @override
  String get settingsSmartDescInAnyCategory => 'in a category';

  @override
  String settingsSmartDescInCategory(String category) {
    return 'in $category';
  }

  @override
  String settingsSmartDescNotReadFor(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'not read for $count days',
      one: 'not read for day',
    );
    return '$_temp0';
  }

  @override
  String settingsSmartDescOnTracker(String status) {
    String _temp0 = intl.Intl.selectLogic(status, {
      'planToRead': 'plan to read on a tracker',
      'reading': 'reading on a tracker',
      'onHold': 'on hold on a tracker',
      'dropped': 'dropped on a tracker',
      'completed': 'completed on a tracker',
      'other': 'any on a tracker',
    });
    return '$_temp0';
  }

  @override
  String settingsSmartDescPublishingStatus(String status) {
    String _temp0 = intl.Intl.selectLogic(status, {
      'ongoing': 'ongoing',
      'completed': 'completed',
      'publishingFinished': 'publishing finished',
      'onHiatus': 'on hiatus',
      'cancelled': 'cancelled',
      'licensed': 'licensed',
      'other': 'unknown',
    });
    return '$_temp0';
  }

  @override
  String settingsSmartDescReadWithin(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'read in the last $count days',
      one: 'read in the last day',
    );
    return '$_temp0';
  }

  @override
  String settingsSmartDescUnreadAtLeast(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count+ unread',
    );
    return '$_temp0';
  }

  @override
  String settingsSmartDescUpdatedWithin(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'updated in the last $count days',
      one: 'updated in the last day',
    );
    return '$_temp0';
  }

  @override
  String get settingsSmartEdit => 'Edit smart category';

  @override
  String get settingsSmartEditHint => 'Edits the smart category';

  @override
  String settingsSmartFooter(String marker) {
    return 'Smart categories fill themselves from rules and show after your categories in the library, marked with $marker. Series can\'t be moved into them by hand.';
  }

  @override
  String get settingsSmartGenre => 'Genre';

  @override
  String get settingsSmartHideDefault =>
      'Hide Default when smart categories cover it';

  @override
  String get settingsSmartHideDefaultFooter =>
      'Default hides while every series in it also shows in a smart category, and comes back as soon as one doesn\'t. Nothing changes category.';

  @override
  String get settingsSmartKindDownloaded => 'Has downloaded chapters';

  @override
  String get settingsSmartKindGenreIs => 'Genre is';

  @override
  String get settingsSmartKindGenreIsNot => 'Genre isn\'t';

  @override
  String get settingsSmartKindHasUnread => 'Has unread chapters';

  @override
  String get settingsSmartKindInCategory => 'In category';

  @override
  String get settingsSmartKindLastReadMoreThan => 'Last read more than';

  @override
  String get settingsSmartKindLastReadWithin => 'Last read within';

  @override
  String get settingsSmartKindPublishingStatus => 'Publishing status is';

  @override
  String get settingsSmartKindSourceIs => 'Source is';

  @override
  String get settingsSmartKindTrackerStatus => 'Tracker status is';

  @override
  String get settingsSmartKindUnreadAtLeast => 'Unread chapters at least';

  @override
  String get settingsSmartKindUpdatedWithin => 'Updated within';

  @override
  String get settingsSmartMatchesNow => 'Matches now';

  @override
  String get settingsSmartMustMatch => 'Series must match';

  @override
  String get settingsSmartName => 'Name';

  @override
  String get settingsSmartNew => 'New smart category';

  @override
  String get settingsSmartNoCategories => 'You have no categories yet.';

  @override
  String get settingsSmartNoMatches => 'No series match yet.';

  @override
  String get settingsSmartNoRules => 'No rules yet';

  @override
  String settingsSmartOr(String first, String second) {
    return '$first or $second';
  }

  @override
  String get settingsSmartPresetBingeReady => 'Binge-ready';

  @override
  String get settingsSmartPresetBingeReadyInfo => '10 or more unread chapters';

  @override
  String get settingsSmartPresetFinished => 'Finished on tracker';

  @override
  String get settingsSmartPresetFinishedInfo => 'Marked completed on a tracker';

  @override
  String get settingsSmartPresetHeader => 'Start from a preset';

  @override
  String get settingsSmartPresetStalled => 'Stalled';

  @override
  String get settingsSmartPresetStalledInfo =>
      'Unread chapters, not read for a month';

  @override
  String get settingsSmartPresetUpdatedThisWeek => 'Updated this week';

  @override
  String get settingsSmartPresetUpdatedThisWeekInfo =>
      'A chapter came out in the last 7 days';

  @override
  String settingsSmartPublishingStatus(String status) {
    String _temp0 = intl.Intl.selectLogic(status, {
      'ongoing': 'Ongoing',
      'completed': 'Completed',
      'publishingFinished': 'Publishing finished',
      'onHiatus': 'On hiatus',
      'cancelled': 'Cancelled',
      'licensed': 'Licensed',
      'other': 'Unknown',
    });
    return '$_temp0';
  }

  @override
  String get settingsSmartRules => 'Rules';

  @override
  String get settingsSmartRulesFooter => 'Swipe a rule to remove it.';

  @override
  String settingsSmartSeriesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count series',
    );
    return '$_temp0';
  }

  @override
  String get settingsSmartShowInLibrary => 'Show in library';

  @override
  String get settingsSmartTrackCompleted => 'Completed';

  @override
  String get settingsSmartTrackDropped => 'Dropped';

  @override
  String get settingsSmartTrackOnHold => 'On hold';

  @override
  String get settingsSmartTrackPlanToRead => 'Plan to read';

  @override
  String get settingsSmartTrackReading => 'Reading';

  @override
  String get settingsSmartValue => 'Value';

  @override
  String get settingsSourceHealth => 'Source health';

  @override
  String get settingsSources => 'Sources';

  @override
  String get settingsSourcesFooter =>
      'Each type of title lists its own sources in Browse; adding and removing them happens here.';

  @override
  String settingsSourcesSubtitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count installed · repos, add-ons, servers',
    );
    return '$_temp0';
  }

  @override
  String get settingsStatistics => 'Statistics';

  @override
  String get settingsStepperDecrement => 'Decrement';

  @override
  String get settingsStepperIncrement => 'Increment';

  @override
  String settingsSubtitleBackground(int percent) {
    return 'Background $percent%';
  }

  @override
  String get settingsSubtitleEdge => 'Edge';

  @override
  String get settingsSubtitlePosition => 'Position';

  @override
  String get settingsSubtitleSize => 'Size';

  @override
  String get settingsSubtitleTextColour => 'Text colour';

  @override
  String get settingsSubtitleWeight => 'Weight';

  @override
  String get settingsTabBarDock => 'Dock';

  @override
  String get settingsTabBarFloating => 'Floating';

  @override
  String get settingsTabBarNative => 'Native';

  @override
  String get settingsTabBrowse => 'Browse';

  @override
  String get settingsTabIconsOutlined => 'Outlined';

  @override
  String get settingsTabLibrary => 'Library';

  @override
  String get settingsTabRecents => 'Recents';

  @override
  String get settingsTabSearch => 'Search';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsTitleActionDownload => 'Download';

  @override
  String get settingsTitleActionLibrary => 'Library';

  @override
  String get settingsTitleActionSelect => 'Select';

  @override
  String get settingsTitleActionShare => 'Share';

  @override
  String get settingsTitleActionTrailer => 'Trailer';

  @override
  String get settingsTitleMenuEditCategories => 'Edit categories';

  @override
  String get settingsTitleMenuFindDetails => 'Find details';

  @override
  String get settingsTitleMenuMarkAllRead => 'Mark all as read';

  @override
  String get settingsTitleMenuMarkWatched => 'Mark as watched';

  @override
  String get settingsTitleMenuMatchAniList => 'Match with AniList';

  @override
  String get settingsTitleMenuMigrate => 'Migrate';

  @override
  String get settingsTitleMenuOpenBrowser => 'Open in browser';

  @override
  String get settingsTitleMenuOpenWebView => 'Open in WebView';

  @override
  String get settingsTitleMenuRecommend => 'Recommend to a friend';

  @override
  String get settingsTitleMenuRefresh => 'Refresh';

  @override
  String get settingsTitleMenuRefreshAndKind => 'Refresh and kind';

  @override
  String get settingsTitleMenuSearchElsewhere => 'Search elsewhere';

  @override
  String get settingsTitleMenuSelectChapters => 'Select chapters';

  @override
  String get settingsTitleMenuSourceSettings => 'Source settings';

  @override
  String get settingsTitleMenuSuggest => 'Suggest to a friend';

  @override
  String get settingsTitlePagesAddButton => 'Add a button';

  @override
  String get settingsTitlePagesBarCompact => 'Compact';

  @override
  String get settingsTitlePagesBarConnected => 'Connected';

  @override
  String get settingsTitlePagesBarTiles => 'Tiles';

  @override
  String get settingsTitlePagesButtonBar => 'Button bar';

  @override
  String get settingsTitlePagesChooseAndOrder => 'Choose and order';

  @override
  String get settingsTitlePagesCustomizePage => 'Customize page';

  @override
  String get settingsTitlePagesIconTheme => 'Theme colour';

  @override
  String get settingsTitlePagesIconWhite => 'White';

  @override
  String get settingsTitlePagesIcons => 'Icons';

  @override
  String get settingsTitlePagesInLibrary => 'In library';

  @override
  String get settingsTitlePagesInTheBar => 'In the bar';

  @override
  String settingsTitlePagesInTheBarFooter(int max, String style) {
    return 'Up to 3 in Connected with the label beside the icon (4 or 5 put it under), $max in the $style style here. Swipe a button to remove it.';
  }

  @override
  String settingsTitlePagesItemCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
    );
    return '$_temp0';
  }

  @override
  String get settingsTitlePagesKindAnime => 'Anime';

  @override
  String get settingsTitlePagesKindBooks => 'Books';

  @override
  String get settingsTitlePagesKindManga => 'Manga';

  @override
  String get settingsTitlePagesKindMovies => 'Movies';

  @override
  String get settingsTitlePagesMenu => '⋯ Menu';

  @override
  String get settingsTitlePagesMenuFooter =>
      'Actions that aren\'t in the bar (or at the top right) always show first, and can\'t be hidden. Customize page… is always the last entry.';

  @override
  String get settingsTitlePagesOriginalTitle => 'Original title';

  @override
  String get settingsTitlePagesOtherTitle => 'Other title';

  @override
  String get settingsTitlePagesPreview => 'Preview of a title page';

  @override
  String get settingsTitlePagesPreviewOngoing => 'Ongoing';

  @override
  String get settingsTitlePagesResetTitle =>
      'Reset this layout to its default?';

  @override
  String get settingsTitlePagesSameFooter =>
      'Each type keeps its own layout; Same for every type uses this one everywhere.';

  @override
  String get settingsTitlePagesSameForEvery => 'Same for every type';

  @override
  String get settingsTitlePagesShareButton => 'Share button';

  @override
  String get settingsTitlePagesShareButtonSubtitle =>
      'Next to ⋯, as one glass capsule';

  @override
  String get settingsTitlePagesShowOtherTitle => 'Show other title';

  @override
  String get settingsTitlePagesShowOtherTitleSubtitle =>
      'The original or English title under the name, when there is one';

  @override
  String get settingsTitlePagesTitle => 'Title pages';

  @override
  String get settingsTitlePagesTitleHeader => 'Title';

  @override
  String get settingsTitlePagesTopRight => 'Top right';

  @override
  String get settingsTorrentStreaming => 'Torrent streaming';

  @override
  String settingsUpdateAddToSideStore(String name) {
    return 'Add $name to SideStore';
  }

  @override
  String get settingsUpdateAutomatic => 'Automatically check for updates';

  @override
  String get settingsUpdateAvailable => 'Update available';

  @override
  String get settingsUpdateCheck => 'Check for updates';

  @override
  String get settingsUpdateDownload => 'Download update';

  @override
  String get settingsUpdateInstallSideStore => 'Install with SideStore';

  @override
  String settingsUpdateInstallVersion(String version) {
    return 'Install $version';
  }

  @override
  String settingsUpdateInstalled(String version) {
    return 'Installed: $version.';
  }

  @override
  String settingsUpdateInstalledShort(String version) {
    return 'Installed: $version';
  }

  @override
  String get settingsUpdateLater => 'Later';

  @override
  String get settingsUpdateNoNotes => 'No release notes.';

  @override
  String get settingsUpdateOffline => 'You\'re offline.';

  @override
  String get settingsUpdateRateLimited =>
      'GitHub\'s rate limit was reached. Try again later.';

  @override
  String settingsUpdateReleased(String date) {
    return 'Released $date';
  }

  @override
  String settingsUpdateServerError(int code) {
    return 'The update server answered with error $code.';
  }

  @override
  String settingsUpdateSideStoreFooter(String name) {
    return 'Updates install through SideStore (or AltStore). Adding $name as a SideStore source also lets SideStore update it.';
  }

  @override
  String get settingsUpdateSkipVersion => 'Skip this version';

  @override
  String get settingsUpdateTimeout =>
      'The update server didn\'t answer in time.';

  @override
  String get settingsUpdateUnreadable => 'The release list couldn\'t be read.';

  @override
  String get settingsUpdateUpToDate => 'Up to date';

  @override
  String get settingsVideoDownloads => 'Video downloads';

  @override
  String get settingsWatching => 'Watching';

  @override
  String get settingsWatchingAllLanguages => 'All languages';

  @override
  String get settingsWatchingAudioSubtitles => 'Audio and subtitles';

  @override
  String get settingsWatchingAudioSubtitlesFooter =>
      'A title remembers the subtitle language and audio track you last picked for it. OpenSubtitles needs the title\'s IMDb id.';

  @override
  String get settingsWatchingAutoPip => 'Picture in Picture on leaving the app';

  @override
  String get settingsWatchingAutoplay => 'Autoplay next episode';

  @override
  String get settingsWatchingBackgroundPlay => 'Keep playing in the background';

  @override
  String get settingsWatchingBackgroundPlaySubtitle =>
      'Sound continues when you leave the app without picture in picture';

  @override
  String get settingsWatchingDiscover => 'Discover';

  @override
  String get settingsWatchingDoubleTapSeek => 'Double-tap to seek';

  @override
  String get settingsWatchingDownloadsStorage => 'Downloads and storage';

  @override
  String get settingsWatchingEditDiscover => 'Edit Discover';

  @override
  String get settingsWatchingEditDiscoverSubtitle =>
      'Reorder or hide Discover\'s rows';

  @override
  String get settingsWatchingMarkWatchedAt => 'Mark watched at';

  @override
  String get settingsWatchingOffline => 'Offline';

  @override
  String get settingsWatchingOpenSubtitles =>
      'Find missing subtitles on OpenSubtitles';

  @override
  String get settingsWatchingOpeningFooter =>
      'Off by default: episodes open on the watch page, with the video on top and the episode list below. Leave full screen any time to get back to it. On iPad the player opens full screen in the window you use, without turning.';

  @override
  String get settingsWatchingOpeningHeader => 'Opening an episode';

  @override
  String get settingsWatchingPlaybackFlow => 'Playback flow';

  @override
  String get settingsWatchingPlaybackFlowFooter =>
      'Button shows a Skip pill; Auto skips on its own with an Undo. An episode also counts as watched when its ending starts, if that comes first. Trackers update then.';

  @override
  String get settingsWatchingPlayerEngine => 'Player engine';

  @override
  String get settingsWatchingPlayerHeader => 'Player';

  @override
  String get settingsWatchingQualityAuto => 'Auto';

  @override
  String get settingsWatchingQualityCellular => 'Default quality on cellular';

  @override
  String get settingsWatchingQualityData => 'Quality and data';

  @override
  String get settingsWatchingQualityFooter =>
      'Cellular includes Low Data Mode and personal hotspots.';

  @override
  String get settingsWatchingQualityWifi => 'Default quality on Wi-Fi';

  @override
  String get settingsWatchingSearchLanguages => 'Search languages';

  @override
  String settingsWatchingSeconds(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count seconds',
    );
    return '$_temp0';
  }

  @override
  String get settingsWatchingShowAdult => 'Show adult titles';

  @override
  String get settingsWatchingShowAdultSubtitle =>
      'Includes AniList\'s 18+ titles in Discover, Schedule and search';

  @override
  String get settingsWatchingSkipFiller => 'Skip filler on autoplay';

  @override
  String get settingsWatchingSkipIntro => 'Skip intro';

  @override
  String get settingsWatchingSkipOutro => 'Skip outro';

  @override
  String get settingsWatchingSkipRecap => 'Skip recap';

  @override
  String get settingsWatchingStartFullScreen => 'Start in full screen';

  @override
  String get settingsWatchingStartFullScreenSubtitle =>
      'Opens straight into the full-screen player, turned sideways.';

  @override
  String get settingsWatchingStreamCellular => 'Stream on cellular';

  @override
  String get settingsWatchingStremioAddons => 'Stremio add-ons';

  @override
  String get settingsWatchingStremioFooter =>
      'Peer-to-peer (P2P) playback of the torrent and magnet streams add-ons return, with a VPN by default. TorBox (debrid) plays the ones it has cached from its servers instead.';

  @override
  String get settingsWatchingSubtitleLanguages => 'Subtitle languages';

  @override
  String get settingsWatchingSubtitleStyle => 'Subtitle style';

  @override
  String get settingsWatchingVolumeBoost => 'Volume boost up to 200%';

  @override
  String get settingsWatchingWhenEpisodeOpens => 'When an episode opens';

  @override
  String get settingsWatchingYourLanguages => 'Your languages';

  @override
  String get settingsWatchingYourLanguagesFooter =>
      'The player lists subtitles in these languages. Others stay one tap away under Show all languages. Subtitles without a language are always shown under Other. The first one a stream has is picked; without any, subtitles start off.';

  @override
  String get settingsWhatGetsUpdated => 'What gets updated';

  @override
  String get settingsYorinAccount => 'Yorin account';

  @override
  String get socialAchievementArchivist => 'Archivist';

  @override
  String get socialAchievementArchivistRule => 'Read 1,000 chapters';

  @override
  String get socialAchievementBookworm => 'Bookworm';

  @override
  String get socialAchievementBookwormRule => 'Read 100 chapters';

  @override
  String get socialAchievementChampion => 'Champion';

  @override
  String get socialAchievementChampionRule => 'Win a challenge';

  @override
  String get socialAchievementCollector => 'Collector';

  @override
  String get socialAchievementCollectorRule => 'Read 25 different series';

  @override
  String get socialAchievementDynasty => 'Dynasty';

  @override
  String get socialAchievementDynastyRule => 'Win 3 challenges in a row';

  @override
  String get socialAchievementEarlyBird => 'Early Bird';

  @override
  String get socialAchievementEarlyBirdRule =>
      '50 chapters between 5:00 and 9:00';

  @override
  String get socialAchievementFirstChapter => 'First Chapter';

  @override
  String get socialAchievementFirstChapterRule => 'Read your first chapter';

  @override
  String get socialAchievementGenreHopper => 'Genre Hopper';

  @override
  String get socialAchievementGenreHopperRule => 'Read 10 different genres';

  @override
  String get socialAchievementLibraryCard => 'Library Card';

  @override
  String get socialAchievementLibraryCardRule => 'Read 500 chapters';

  @override
  String get socialAchievementMarathoner => 'Marathoner';

  @override
  String get socialAchievementMarathonerRule => 'Read for 10 hours in total';

  @override
  String get socialAchievementNightOwl => 'Night Owl';

  @override
  String get socialAchievementNightOwlRule =>
      '50 chapters between 0:00 and 5:00';

  @override
  String get socialAchievementPerfectionist => 'Perfectionist';

  @override
  String get socialAchievementPerfectionistRule => 'Complete 7 perfect days';

  @override
  String get socialAchievementTasteMaker => 'Taste Maker';

  @override
  String get socialAchievementTasteMakerRule =>
      '3 of your suggestions added by friends';

  @override
  String get socialAchievementUnlocked => 'Unlocked';

  @override
  String get socialAchievementUnstoppable => 'Unstoppable';

  @override
  String get socialAchievementUnstoppableRule => 'Read 30 days in a row';

  @override
  String get socialAchievementWeekWarrior => 'Week Warrior';

  @override
  String get socialAchievementWeekWarriorRule => 'Read 7 days in a row';

  @override
  String get socialAchievements => 'Achievements';

  @override
  String get socialActivity => 'Activity';

  @override
  String get socialActivityEmpty => 'Nothing read yet.';

  @override
  String socialAgoDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count d ago',
    );
    return '$_temp0';
  }

  @override
  String socialAgoHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count h ago',
    );
    return '$_temp0';
  }

  @override
  String socialAgoMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count min ago',
    );
    return '$_temp0';
  }

  @override
  String get socialAgoNow => 'just now';

  @override
  String socialAlertCommented(String name, String read, String comment) {
    return '$name commented on $read: “$comment”';
  }

  @override
  String socialAlertCommentedMany(String people, String reads) {
    return '$people commented on $reads';
  }

  @override
  String socialAlertManyPeople(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$name and $count others',
      one: '$name and 1 other',
    );
    return '$_temp0';
  }

  @override
  String socialAlertMore(String message, int count) {
    return '$message (+$count more)';
  }

  @override
  String socialAlertReacted(String name, String emoji, String read) {
    return '$name reacted $emoji to $read';
  }

  @override
  String socialAlertReactedMany(String people, String reads) {
    return '$people reacted to $reads';
  }

  @override
  String socialAlertTwoPeople(String first, String second) {
    return '$first and $second';
  }

  @override
  String get socialAlertYourRead => 'your read';

  @override
  String socialAlertYourReads(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count of your reads',
      one: '1 of your reads',
    );
    return '$_temp0';
  }

  @override
  String get socialAlertsFooter =>
      'Notifications on this device when a friend passes you (today, a challenge or the season) or reacts to and comments on your reads.';

  @override
  String get socialAlertsFooterWhen =>
      'Checked when the app opens and in background refresh.';

  @override
  String get socialAlertsHeader => 'Arena alerts';

  @override
  String get socialAlertsOvertake => 'Overtake alerts';

  @override
  String get socialAlertsSocial => 'Reaction & comment alerts';

  @override
  String get socialAppAndroid => 'Yorin for Android';

  @override
  String get socialArenaSectionExplanation =>
      'Today\'s duel with your rival, the running challenge and your daily quests.';

  @override
  String get socialArenaShort => 'Arena';

  @override
  String get socialArenaTitle => 'Reading Arena';

  @override
  String get socialBetButton => '🎲 Bet XP on yourself';

  @override
  String socialBetCloses(String time) {
    return 'Bets close $time from now.';
  }

  @override
  String socialBetLost(int xp) {
    return '🎲 Bet lost: −$xp XP';
  }

  @override
  String socialBetMine(int stake, String challenge) {
    return 'You bet $stake XP you\'d win $challenge 🎲';
  }

  @override
  String socialBetOther(String name, int stake) {
    return '$name bet $stake XP 🎲';
  }

  @override
  String get socialBetRules =>
      'Win the challenge and get your stake back twice; lose it and it is gone.';

  @override
  String socialBetTitle(String challenge) {
    return 'Bet on $challenge';
  }

  @override
  String socialBetWon(int xp) {
    return '🎲 Bet won: +$xp XP';
  }

  @override
  String socialBoardEmpty(String period) {
    return 'No chapters $period yet.';
  }

  @override
  String get socialCantReach => 'Can\'t reach the Arena';

  @override
  String socialCardAccessibility(String rank, String name) {
    return '$rank card: $name';
  }

  @override
  String get socialCardAlbum => 'Card album';

  @override
  String get socialCardCantMake => 'Can\'t make the card';

  @override
  String get socialCardClearFilters => 'Clear filters';

  @override
  String get socialCardCollection => 'Collection';

  @override
  String get socialCardCriterionAction => 'Action';

  @override
  String get socialCardCriterionArtQuality => 'Art quality';

  @override
  String get socialCardCriterionComposition => 'Composition';

  @override
  String get socialCardCriterionEmotion => 'Emotion';

  @override
  String get socialCardCriterionIconic => 'Iconic';

  @override
  String get socialCardCriterionStory => 'Story';

  @override
  String get socialCardCropHint =>
      'Pinch and drag to frame the panel (zoom out to fit all of it).';

  @override
  String get socialCardCropJudge => 'The judge sees this crop.';

  @override
  String get socialCardCustom => '✨ Custom';

  @override
  String socialCardDailyLimit(int used, int limit) {
    return 'Come back tomorrow ($used/$limit today)';
  }

  @override
  String get socialCardDeleteMessage =>
      'It\'s gone for good, and it doesn\'t give back today\'s pull.';

  @override
  String socialCardDeleteTitle(String name) {
    return 'Delete $name?';
  }

  @override
  String socialCardFeed(String name, String rank, String card) {
    return '$name pulled $rank · $card';
  }

  @override
  String get socialCardFlip => 'Flip';

  @override
  String get socialCardForging => '✨ Forging a custom frame…';

  @override
  String get socialCardFromFriends => 'From friends';

  @override
  String get socialCardHowTo =>
      'Open any chapter → screenshot button → Make a card';

  @override
  String get socialCardJoinArena => 'Join the Reading Arena to collect cards.';

  @override
  String get socialCardJoinTitle => 'Join the Reading Arena';

  @override
  String get socialCardJudgeBusy =>
      'The card judge is busy right now — try again in a minute.';

  @override
  String get socialCardJudgeResting =>
      'The card judge is resting for today. Try again tomorrow.';

  @override
  String get socialCardJudgeScores => 'Judge\'s scores';

  @override
  String get socialCardJudgeStudying => 'The judge is studying your panel';

  @override
  String get socialCardMake => 'Make a card';

  @override
  String get socialCardMakeShort => 'Card';

  @override
  String get socialCardNameLabel => 'Character name (optional)';

  @override
  String get socialCardNamePlaceholder => 'Leave empty and the AI names it';

  @override
  String get socialCardNoCardThisTime => 'No card this time';

  @override
  String get socialCardNoEncoder => 'This build cannot encode images yet.';

  @override
  String get socialCardNoMatch => 'No cards match';

  @override
  String get socialCardNone => 'No cards yet.';

  @override
  String get socialCardNotAPanel => 'That doesn\'t look like a panel.';

  @override
  String get socialCardNotFound => 'Card not found';

  @override
  String socialCardNumber(String serial) {
    return 'No. $serial';
  }

  @override
  String get socialCardOriginalPanel => 'Original panel';

  @override
  String get socialCardOutOfPulls => 'Out of pulls';

  @override
  String socialCardPagerCaption(int position, int count, String owner) {
    return '$position of $count · $owner';
  }

  @override
  String socialCardPointsToRank(num points, String value, String rank) {
    String _temp0 = intl.Intl.pluralLogic(
      points,
      locale: localeName,
      other: '$value points from Rank $rank',
    );
    return '$_temp0';
  }

  @override
  String get socialCardPreparingPanel => 'Preparing the panel…';

  @override
  String get socialCardPrint => 'Print';

  @override
  String socialCardPrintCaption(String name, String serial) {
    return '$name · $serial · 63 × 88 mm · print at 100 %';
  }

  @override
  String socialCardPulledToday(int used, int limit) {
    return 'Pulled today $used/$limit';
  }

  @override
  String socialCardRank(String rank) {
    return 'Rank $rank';
  }

  @override
  String get socialCardRankCalculating => 'CALCULATING RANK';

  @override
  String get socialCardRankCalculatingSpoken => 'Calculating rank';

  @override
  String get socialCardRankLocked => 'RANK LOCKED';

  @override
  String socialCardRankLockedSpoken(String rank) {
    return 'Rank $rank';
  }

  @override
  String get socialCardRarest => 'Rarest';

  @override
  String get socialCardRarestCard => 'Rarest card';

  @override
  String get socialCardSaveBack => 'Save back';

  @override
  String socialCardSaveFailed(String error) {
    return 'Couldn\'t save: $error';
  }

  @override
  String get socialCardSaveFront => 'Save front';

  @override
  String get socialCardSaveImage => 'Save image';

  @override
  String get socialCardSaved => 'Saved to Photos';

  @override
  String get socialCardScopeEveryone => 'Everyone';

  @override
  String get socialCardScopeEveryoneHeading => 'Everyone\'s cards';

  @override
  String get socialCardScopeMine => 'Mine';

  @override
  String get socialCardScopeMineHeading => 'My collection';

  @override
  String socialCardSeason(int season, String year) {
    return 'S$season·$year';
  }

  @override
  String socialCardSection(int season, String year) {
    return 'Season $season · $year';
  }

  @override
  String socialCardSortBy(String order) {
    return 'Sort: $order';
  }

  @override
  String get socialCardSortNewest => 'Newest';

  @override
  String get socialCardSortOldest => 'Oldest';

  @override
  String get socialCardSortOwner => 'Owner';

  @override
  String get socialCardSortRank => 'Rank';

  @override
  String get socialCardSortSeries => 'Series';

  @override
  String get socialCardStatAura => 'AURA';

  @override
  String get socialCardStatAuraShort => 'AUR';

  @override
  String get socialCardStatDrama => 'DRAMA';

  @override
  String get socialCardStatDramaShort => 'DRA';

  @override
  String get socialCardStatPower => 'POWER';

  @override
  String get socialCardStatPowerShort => 'POW';

  @override
  String get socialCardSummon => 'Summon card';

  @override
  String get socialCardSummonFailed =>
      'Something went wrong summoning the card. Try again.';

  @override
  String get socialCardSummonTimeout =>
      'The summoning took too long. Try again in a minute.';

  @override
  String get socialCardSummoning => 'Summoning…';

  @override
  String get socialCardThemeAction => 'Action';

  @override
  String get socialCardThemeComedy => 'Comedy';

  @override
  String get socialCardThemeDrama => 'Drama';

  @override
  String get socialCardThemeFantasy => 'Fantasy';

  @override
  String get socialCardThemeHorror => 'Horror';

  @override
  String get socialCardThemeIsekai => 'Isekai';

  @override
  String get socialCardThemeMartialArts => 'Martial arts';

  @override
  String get socialCardThemeMystery => 'Mystery';

  @override
  String get socialCardThemeNeutral => 'Neutral';

  @override
  String get socialCardThemeRomance => 'Romance';

  @override
  String get socialCardThemeScifi => 'Sci-fi';

  @override
  String get socialCardThemeSliceOfLife => 'Slice of life';

  @override
  String get socialCardThemeSports => 'Sports';

  @override
  String get socialCardTryAnotherCrop => 'Try another crop';

  @override
  String get socialCardUploading => 'Uploading the panel…';

  @override
  String get socialCardViewerClose => 'Close';

  @override
  String get socialCardViewerFlipHint =>
      'Use the actions to flip the card over or close the viewer.';

  @override
  String get socialCardViewerHint =>
      'Drag to turn · double-tap to flip · pinch to zoom';

  @override
  String socialCardViewerLabel(String name, String grade, String side) {
    String _temp0 = intl.Intl.selectLogic(side, {
      'front': 'front',
      'other': 'back',
    });
    return '$name, $grade, showing the $_temp0';
  }

  @override
  String get socialCardViewerOpen => '3D view';

  @override
  String get socialCards => 'Cards';

  @override
  String socialCardsCollected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cards collected',
    );
    return '$_temp0';
  }

  @override
  String socialCardsInArena(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count in the Arena',
    );
    return '$_temp0';
  }

  @override
  String socialCardsMine(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count mine',
    );
    return '$_temp0';
  }

  @override
  String socialCardsOpen(String name) {
    return 'Open $name';
  }

  @override
  String get socialCardsSeeAll => 'See all';

  @override
  String get socialCardsSeeAllLabel => 'See all cards';

  @override
  String get socialCelebrationChallengeWon => 'Challenge won!';

  @override
  String socialCelebrationChallengeWonMessage(String challenge) {
    return '$challenge is yours';
  }

  @override
  String socialCelebrationLevel(int level) {
    return 'Level $level!';
  }

  @override
  String socialCelebrationLevelMessage(String name) {
    return 'You\'re a $name now';
  }

  @override
  String get socialCelebrationPerfectDay => 'Perfect day!';

  @override
  String get socialCelebrationPerfectDayMessage => 'All three quests done';

  @override
  String socialCelebrationQuest(int xp) {
    return 'Quest complete · +$xp XP';
  }

  @override
  String socialCelebrationTier(String tier) {
    return '$tier tier!';
  }

  @override
  String socialCelebrationTierMessage(String season) {
    return 'You ranked up in $season';
  }

  @override
  String get socialCelebrationTookLead => 'You took the lead!';

  @override
  String socialCelebrationTookLeadMessage(String name) {
    return 'Ahead of $name today';
  }

  @override
  String socialChallengeLeads(String name) {
    return '$name leads';
  }

  @override
  String get socialChallengeNoScore => 'No score yet';

  @override
  String get socialChallengeNobodyWon => 'Nobody won';

  @override
  String get socialChallengeSharedWin => 'Shared win';

  @override
  String get socialChallengeTiedTop => 'Tied at the top';

  @override
  String socialChallengeWon(String name) {
    return '$name won';
  }

  @override
  String get socialChallengeYouLead => 'You lead';

  @override
  String get socialChallengeYouWon => 'You won';

  @override
  String get socialChallenges => 'Challenges';

  @override
  String get socialChallengesNone => 'No challenges scheduled right now.';

  @override
  String socialChapterCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
      one: '1 chapter',
    );
    return '$_temp0';
  }

  @override
  String socialChapterCountDecimal(num count, String number) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$number chapters',
      one: '$number chapter',
    );
    return '$_temp0';
  }

  @override
  String socialChapterShort(String number) {
    return 'Ch. $number';
  }

  @override
  String socialChaptersShort(int count) {
    return '$count ch';
  }

  @override
  String get socialChooseAvatar => 'Choose profile picture';

  @override
  String get socialCommentPlaceholder => 'Add a comment';

  @override
  String get socialCommentSend => 'Send';

  @override
  String get socialComments => 'Comments';

  @override
  String get socialCommentsEmpty => 'No comments yet — say something!';

  @override
  String get socialDailyQuests => 'Daily quests';

  @override
  String socialDayDate(String weekday, int day, String month) {
    String _temp0 = intl.Intl.selectLogic(weekday, {
      'd1': 'Monday',
      'd2': 'Tuesday',
      'd3': 'Wednesday',
      'd4': 'Thursday',
      'd5': 'Friday',
      'd6': 'Saturday',
      'd7': 'Sunday',
      'other': '$weekday',
    });
    String _temp1 = intl.Intl.selectLogic(month, {
      'm1': 'Jan',
      'm2': 'Feb',
      'm3': 'Mar',
      'm4': 'Apr',
      'm5': 'May',
      'm6': 'Jun',
      'm7': 'Jul',
      'm8': 'Aug',
      'm9': 'Sep',
      'm10': 'Oct',
      'm11': 'Nov',
      'm12': 'Dec',
      'other': '$month',
    });
    return '$_temp0, $day $_temp1';
  }

  @override
  String get socialDayToday => 'Today';

  @override
  String get socialDayYesterday => 'Yesterday';

  @override
  String socialDaysEnd(String timezone) {
    return 'Days end at midnight in $timezone.';
  }

  @override
  String socialDaysShort(int count) {
    return '$count d';
  }

  @override
  String socialDurationDays(int count) {
    return '${count}d';
  }

  @override
  String socialDurationHours(int count) {
    return '${count}h';
  }

  @override
  String socialDurationMinutes(int count) {
    return '${count}m';
  }

  @override
  String socialDurationSeconds(int count) {
    return '${count}s';
  }

  @override
  String get socialDurationUnderAMinute => '<1m';

  @override
  String get socialEndsIn => 'ends in';

  @override
  String get socialErrorInvalidResponse =>
      'The Arena server sent something unexpected.';

  @override
  String get socialErrorLeaguePrivate =>
      'This League is private. Ask the League\'s owner to add you.';

  @override
  String get socialErrorNotConfigured =>
      'The Arena is not configured in this build.';

  @override
  String get socialErrorNotRegistered => 'You haven\'t joined the Arena yet.';

  @override
  String socialErrorServerRefused(int status) {
    return 'The Arena server said no ($status).';
  }

  @override
  String socialErrorServerTrouble(int status) {
    return 'The Arena server is having trouble ($status). Try again later.';
  }

  @override
  String get socialErrorSessionExpired =>
      'Your Arena session expired. Reset the player to sign in again.';

  @override
  String socialFeedRead(String name, String chapter, String title) {
    return '$name read $chapter of $title';
  }

  @override
  String get socialGenreContested => 'contested';

  @override
  String get socialGenreTaken => 'taken';

  @override
  String get socialGenreUnclaimed => 'unclaimed';

  @override
  String get socialGenreWars => 'Genre wars';

  @override
  String get socialGenreYours => 'yours';

  @override
  String get socialHeadToHead => 'Head to head';

  @override
  String socialHoursMinutes(int hours, int minutes) {
    return '$hours h $minutes min';
  }

  @override
  String get socialLeaderboards => 'Leaderboards';

  @override
  String get socialLevelArcConqueror => 'Arc Conqueror';

  @override
  String get socialLevelBingeApprentice => 'Binge Apprentice';

  @override
  String get socialLevelChapterChaser => 'Chapter Chaser';

  @override
  String get socialLevelLegendary => 'Legendary Reader';

  @override
  String get socialLevelMangaKnight => 'Manga Knight';

  @override
  String socialLevelName(int level, String name) {
    return 'Level $level · $name';
  }

  @override
  String get socialLevelNovice => 'Novice Reader';

  @override
  String get socialLevelOtakuSage => 'Otaku Sage';

  @override
  String get socialLevelPageTurner => 'Page Turner';

  @override
  String socialLevelShortTier(int level, String tier) {
    return 'Lv $level · $tier';
  }

  @override
  String get socialLevelVolumeLord => 'Volume Lord';

  @override
  String get socialLibrarySettingsArenaAccess =>
      'The Arena stays one tap away from the trophy button and from Settings.';

  @override
  String socialLibrarySettingsCardsRow(String toggle) {
    return '\"$toggle\" adds a row of your latest cards to the top of the library.';
  }

  @override
  String get socialLibrarySettingsDeviceOnly => 'Only on this device.';

  @override
  String get socialLibrarySettingsHeader => 'Arena & Cards';

  @override
  String get socialLive => 'Live';

  @override
  String get socialLoadMore => 'Load more';

  @override
  String socialMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String socialMinutesDecimal(String minutes) {
    return '$minutes min';
  }

  @override
  String socialMonthYear(String month, String year) {
    String _temp0 = intl.Intl.selectLogic(month, {
      'm1': 'January',
      'm2': 'February',
      'm3': 'March',
      'm4': 'April',
      'm5': 'May',
      'm6': 'June',
      'm7': 'July',
      'm8': 'August',
      'm9': 'September',
      'm10': 'October',
      'm11': 'November',
      'm12': 'December',
      'other': '$month',
    });
    return '$_temp0 $year';
  }

  @override
  String get socialNewQuestsIn => 'new quests in';

  @override
  String get socialNextUp => 'NEXT UP';

  @override
  String get socialNotConfiguredHint =>
      'Add the project URL and key to the Friends build configuration and rebuild.';

  @override
  String get socialNotConfiguredMessage =>
      'This build doesn\'t know where the Reading Arena lives yet.';

  @override
  String get socialNotConfiguredTitle => 'Arena not configured';

  @override
  String get socialOpensArena => 'Opens the Arena';

  @override
  String socialOvertakeChallenge(
    String name,
    String challenge,
    String theirs,
    String mine,
    String emoji,
  ) {
    return '$name just passed you in $challenge — $theirs vs $mine $emoji';
  }

  @override
  String socialOvertakeSeason(String name, int season, int theirs, int mine) {
    return '$name just passed you in Season $season — $theirs vs $mine XP 👑';
  }

  @override
  String socialOvertakeToday(String name, int theirs, int mine) {
    return '$name just passed you today — $theirs vs $mine chapters 📚';
  }

  @override
  String socialPastSeasonChip(int season, int place) {
    return 'S$season · #$place';
  }

  @override
  String socialPerfectDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count perfect days',
    );
    return '$_temp0';
  }

  @override
  String get socialPeriodAll => 'All';

  @override
  String get socialPeriodMonth => 'Month';

  @override
  String get socialPeriodPhraseAll => 'of all time';

  @override
  String get socialPeriodPhraseMonth => 'this month';

  @override
  String get socialPeriodPhraseSeason => 'this season';

  @override
  String get socialPeriodPhraseToday => 'today';

  @override
  String get socialPeriodPhraseWeek => 'this week';

  @override
  String get socialPeriodSeason => 'Season';

  @override
  String get socialPeriodToday => 'Today';

  @override
  String get socialPeriodWeek => 'Week';

  @override
  String socialPlaceToday(int place) {
    return '#$place TODAY';
  }

  @override
  String socialPlaceTodayValue(int place) {
    return 'Place $place today';
  }

  @override
  String get socialProfile => 'Profile';

  @override
  String get socialProfileAllTime => 'All time';

  @override
  String socialProfileFromApp(String app) {
    return 'From $app';
  }

  @override
  String get socialProfileGenres => 'Genres';

  @override
  String get socialProfileHours => 'Favourite hours';

  @override
  String socialProfileLevelShort(int level) {
    return 'Lv $level';
  }

  @override
  String get socialProfileLibrary => 'Library';

  @override
  String get socialProfileName => 'Name';

  @override
  String get socialProfileNoGenres => 'No genres yet.';

  @override
  String get socialProfileNoReading => 'No reading yet';

  @override
  String get socialProfileNoTitles => 'No titles this month — yet.';

  @override
  String get socialProfileOtherGenres => 'Other';

  @override
  String socialProfilePeakAt(String hour) {
    return 'Peak at $hour:00';
  }

  @override
  String get socialProfileReadingTime => 'Reading time';

  @override
  String socialProfileRecordSpoken(String name, int won, int lost, int tied) {
    return 'Against $name: $won days won, $lost lost, $tied tied';
  }

  @override
  String get socialProfileRecords => 'Record vs rivals';

  @override
  String get socialProfileRecordsNote =>
      'Finished days since both joined; days nobody read are skipped.';

  @override
  String get socialProfileSeasonHistory => 'Season history';

  @override
  String socialProfileSeasonNow(int xp) {
    return '$xp XP · now';
  }

  @override
  String socialProfileSeasonPlace(int place, int xp) {
    return '#$place · $xp XP';
  }

  @override
  String get socialProfileSeasons => 'Seasons';

  @override
  String get socialProfileSeasonsEmpty =>
      'Finished seasons show up here with their final tier and place.';

  @override
  String get socialProfileTitleHeader => 'Title under your name';

  @override
  String get socialProfileTitleNone => 'None';

  @override
  String socialProfileTopGenres(String list) {
    return 'Top genres: $list';
  }

  @override
  String socialProfileTopSources(String list) {
    return 'Top sources: $list';
  }

  @override
  String get socialProfileTrophies => 'Challenge trophies';

  @override
  String get socialProfileTrophiesEmpty => 'No challenge won yet.';

  @override
  String socialProfileVsPlayer(String name) {
    return 'vs $name';
  }

  @override
  String get socialProfileVsYou => 'vs You';

  @override
  String get socialProfileXPCurveEmpty =>
      'Your XP curve starts after your first day in the Arena.';

  @override
  String socialProfileXPCurveLabel(int xp) {
    return 'XP over time, now $xp XP';
  }

  @override
  String get socialProfileXPOverTime => 'XP over time';

  @override
  String get socialQuestAfterTen => 'Read a chapter after 22:00';

  @override
  String get socialQuestAfterTenShort => 'After 22:00';

  @override
  String get socialQuestBeforeNine => 'Read a chapter before 9:00';

  @override
  String get socialQuestBeforeNineShort => 'Before 9:00';

  @override
  String get socialQuestMinutes20 => 'Read for 20 minutes';

  @override
  String get socialQuestMinutes20Short => '20 min';

  @override
  String get socialQuestMinutes45 => 'Read for 45 minutes';

  @override
  String get socialQuestMinutes45Short => '45 min';

  @override
  String socialQuestMinutesProgress(int value, int target) {
    return '$value/$target min';
  }

  @override
  String get socialQuestNewSeries =>
      'Read a series you haven\'t read this week';

  @override
  String get socialQuestNewSeriesShort => 'New series';

  @override
  String get socialQuestOutRead => 'Out-read your rival today';

  @override
  String get socialQuestOutReadShort => 'Out-read';

  @override
  String get socialQuestRead3 => 'Read 3 chapters';

  @override
  String get socialQuestRead3Short => '3 chapters';

  @override
  String get socialQuestRead5 => 'Read 5 chapters';

  @override
  String get socialQuestRead5Short => '5 chapters';

  @override
  String get socialQuestStreak => 'Keep your streak alive';

  @override
  String get socialQuestStreakShort => 'Streak';

  @override
  String get socialQuestTwoSeries => 'Read 2 different series';

  @override
  String get socialQuestTwoSeriesShort => '2 series';

  @override
  String socialQuestsDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count quests done',
    );
    return '$_temp0';
  }

  @override
  String socialRaceBadgeAhead(String name, String gap) {
    return '$name +$gap';
  }

  @override
  String get socialRaceBadgeTied => 'Tied';

  @override
  String socialRaceRivalAhead(String name, String gap, String title) {
    return '🏁 $name is $gap ahead in $title';
  }

  @override
  String socialRaceTied(String title, String chapter) {
    return '🏁 Neck and neck in $title at Ch. $chapter';
  }

  @override
  String socialRaceYouAhead(String gap, String title) {
    return '🏁 You\'re $gap ahead in $title';
  }

  @override
  String get socialRecapAll => 'All recaps';

  @override
  String socialRecapBest(String day) {
    return 'best $day';
  }

  @override
  String socialRecapBestDayLine(String name, String day) {
    return '$name best day: $day';
  }

  @override
  String socialRecapBetLostLine(String name, String amount) {
    return '$name lost a bet: $amount';
  }

  @override
  String socialRecapBetWonLine(String name, String amount) {
    return '$name won a bet: $amount';
  }

  @override
  String socialRecapChallengeLine(String result) {
    return '🏆 Challenge: $result';
  }

  @override
  String socialRecapGenreContested(String genre) {
    return '$genre: now contested';
  }

  @override
  String socialRecapGenreTook(String genre, String name) {
    return '$genre: $name took it';
  }

  @override
  String socialRecapGenreUnclaimed(String genre) {
    return '$genre: unclaimed';
  }

  @override
  String socialRecapGenreYouTook(String genre) {
    return '$genre: you took it';
  }

  @override
  String get socialRecapHighlights => 'HIGHLIGHTS';

  @override
  String socialRecapLeadChanges(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lead changes',
    );
    return '$_temp0';
  }

  @override
  String socialRecapLeadChangesLine(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lead changes',
      one: '$count lead change',
    );
    return '$_temp0';
  }

  @override
  String socialRecapMine(String chapters, int minutes, int xp) {
    return 'You: $chapters · $minutes min · +$xp XP';
  }

  @override
  String get socialRecapNobodyWon => 'Nobody won';

  @override
  String get socialRecapNotFound => 'Recap not found';

  @override
  String socialRecapOneWon(String name) {
    return '$name won';
  }

  @override
  String socialRecapRange(
    int first,
    String firstMonth,
    int last,
    String lastMonth,
  ) {
    String _temp0 = intl.Intl.selectLogic(firstMonth, {
      'm1': 'Jan',
      'm2': 'Feb',
      'm3': 'Mar',
      'm4': 'Apr',
      'm5': 'May',
      'm6': 'Jun',
      'm7': 'Jul',
      'm8': 'Aug',
      'm9': 'Sep',
      'm10': 'Oct',
      'm11': 'Nov',
      'm12': 'Dec',
      'other': '$firstMonth',
    });
    String _temp1 = intl.Intl.selectLogic(lastMonth, {
      'm1': 'Jan',
      'm2': 'Feb',
      'm3': 'Mar',
      'm4': 'Apr',
      'm5': 'May',
      'm6': 'Jun',
      'm7': 'Jul',
      'm8': 'Aug',
      'm9': 'Sep',
      'm10': 'Oct',
      'm11': 'Nov',
      'm12': 'Dec',
      'other': '$lastMonth',
    });
    return '$first $_temp0 – $last $_temp1';
  }

  @override
  String socialRecapRangeSameMonth(int first, int last, String month) {
    String _temp0 = intl.Intl.selectLogic(month, {
      'm1': 'Jan',
      'm2': 'Feb',
      'm3': 'Mar',
      'm4': 'Apr',
      'm5': 'May',
      'm6': 'Jun',
      'm7': 'Jul',
      'm8': 'Aug',
      'm9': 'Sep',
      'm10': 'Oct',
      'm11': 'Nov',
      'm12': 'Dec',
      'other': '$month',
    });
    return '$first–$last $_temp0';
  }

  @override
  String get socialRecapShare => 'Share';

  @override
  String socialRecapSharedIt(String names) {
    return '$names shared it';
  }

  @override
  String get socialRecapTiedWeek => 'Tied week';

  @override
  String socialRecapTitle(int week) {
    return 'Week $week recap';
  }

  @override
  String socialRecapTopSeriesLine(String name, String title, String chapters) {
    return '$name top series: $title ($chapters)';
  }

  @override
  String get socialRecapUnitChapters => 'chapters';

  @override
  String get socialRecapUnitMinutes => 'min';

  @override
  String get socialRecapUnitXp => 'XP';

  @override
  String socialRecapWonWeek(String name) {
    return '$name won the week 🏆';
  }

  @override
  String get socialRecapsEmpty =>
      'Recaps appear here after the first week ends.';

  @override
  String get socialRecapsTitle => 'Weekly recaps';

  @override
  String get socialRegisterEnter => 'Enter the Arena';

  @override
  String get socialRegisterIntro =>
      'Duel your friends chapter by chapter. Level up, climb the season tiers, finish daily quests and win weekly challenges.';

  @override
  String get socialRegisterIntroStart => 'Everyone starts at 0.';

  @override
  String get socialRegisterNameLength => '1–24 characters.';

  @override
  String get socialRegisterNamePlaceholder => 'Your name';

  @override
  String get socialRegisterNameVisible =>
      'Your friends see this name and picture.';

  @override
  String get socialRegisterPrivacy =>
      'Only chapters you read from now on (series, chapter, time and genres) are shared, and only with the other players in the Arena.';

  @override
  String socialRelativeDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days ago',
    );
    return '$_temp0';
  }

  @override
  String socialRelativeHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hr ago',
    );
    return '$_temp0';
  }

  @override
  String get socialRelativeNow => 'now';

  @override
  String socialRelativeWeeks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count wk ago',
    );
    return '$_temp0';
  }

  @override
  String get socialResetFooter => 'Signs this device out of the Arena.';

  @override
  String get socialResetFooterDetail =>
      'You\'ll start over at 0 as a new player; your old player and its history stay with your friends.';

  @override
  String get socialResetPlayer => 'Reset player';

  @override
  String get socialResetPlayerMessage =>
      'You\'ll leave the Arena on this device and register again as someone new.';

  @override
  String get socialRival => 'Rival';

  @override
  String get socialRivalWaiting => 'Rival waiting…';

  @override
  String get socialRivalry => 'RIVALRY';

  @override
  String get socialRivalryLeadChanges => 'Lead changes';

  @override
  String get socialRivalryNextToYou => 'vs the player next to you';

  @override
  String get socialRivalryRecord => 'Days W–L–T';

  @override
  String get socialRivalryWinStreak => 'Win streak';

  @override
  String socialRivalryWonInARow(String name) {
    return '$name won in a row';
  }

  @override
  String socialSeasonName(int number, String month) {
    return 'Season $number — $month';
  }

  @override
  String socialSeasonShort(int number) {
    return 'Season $number';
  }

  @override
  String socialSeasonXP(int xp) {
    return '$xp season XP';
  }

  @override
  String get socialSeasonXPUnit => 'season XP';

  @override
  String get socialSeriesRaces => 'Series races';

  @override
  String get socialSettingsRowSubtitle => 'Duel, quests and challenges';

  @override
  String get socialShowArenaOnLibrary => 'Show Arena on Library';

  @override
  String get socialShowCardsButtonOnLibrary => 'Show Cards button on Library';

  @override
  String get socialShowCardsOnLibrary => 'Show Cards on Library';

  @override
  String get socialSomeone => 'Someone';

  @override
  String socialStandingBehindBy(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Behind by $count chapters',
      one: 'Behind by 1 chapter',
    );
    return '$_temp0';
  }

  @override
  String get socialStandingBehindOnTime => 'Behind on time read';

  @override
  String socialStandingLeadingBy(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Leading by $count chapters',
      one: 'Leading by 1 chapter',
    );
    return '$_temp0';
  }

  @override
  String get socialStandingLeadingOnTime => 'Leading on time read';

  @override
  String get socialStandingTied => 'Tied for first';

  @override
  String get socialStartsIn => 'starts in';

  @override
  String get socialStatBestDay => 'Best day';

  @override
  String get socialStatChapters => 'Chapters';

  @override
  String get socialStatChaptersRead => 'Chapters read';

  @override
  String get socialStatCompleted => 'Completed';

  @override
  String get socialStatFavouriteHour => 'Favourite hour';

  @override
  String get socialStatInLibrary => 'In library';

  @override
  String get socialStatLongestStreak => 'Longest streak';

  @override
  String get socialStatMeanScore => 'Mean score';

  @override
  String get socialStatPerChapter => 'Per chapter';

  @override
  String get socialStatReadTime => 'Read time';

  @override
  String get socialStatSeries => 'Series';

  @override
  String get socialStatStarted => 'Started';

  @override
  String get socialStatStreak => 'Streak';

  @override
  String get socialStatThisSeason => 'This season';

  @override
  String get socialStatTime => 'Time';

  @override
  String get socialStatTimeRead => 'Time read';

  @override
  String get socialStatTracked => 'Tracked';

  @override
  String socialSuggestFailed(String error) {
    return 'Couldn\'t suggest: $error';
  }

  @override
  String get socialSuggestFriends => 'Friends';

  @override
  String get socialSuggestNobody => 'Nobody else is in the Arena yet.';

  @override
  String get socialSuggestNotePlaceholder => 'Add a note (optional)';

  @override
  String get socialSuggestToFriend => 'Suggest to a friend';

  @override
  String get socialSuggestionAdd => 'Add';

  @override
  String get socialSuggestionAddToLibrary => 'Add to library';

  @override
  String get socialSuggestionAdded => 'Added ✓';

  @override
  String socialSuggestionAddedToLibrary(String title) {
    return 'Added $title to the library';
  }

  @override
  String get socialSuggestionDismiss => 'Dismiss';

  @override
  String get socialSuggestionDismissed => 'Dismissed';

  @override
  String socialSuggestionEventAdded(String name, String title) {
    return '$name added $title';
  }

  @override
  String socialSuggestionEventRead(String name, String title) {
    return '$name read $title';
  }

  @override
  String socialSuggestionEventReceived(String name, String title) {
    return '$name suggested $title';
  }

  @override
  String socialSuggestionEventSent(String title, String name) {
    return 'You suggested $title to $name';
  }

  @override
  String socialSuggestionFrom(String name) {
    return 'From $name';
  }

  @override
  String get socialSuggestionPending => 'Pending';

  @override
  String get socialSuggestionRead => 'Read it 📖';

  @override
  String get socialSuggestionReadIt => 'Read it';

  @override
  String socialSuggestionSentToMany(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Suggested to $count friends',
      one: 'Suggested to 1 friend',
    );
    return '$_temp0';
  }

  @override
  String socialSuggestionSentToOne(String name) {
    return 'Suggested to $name';
  }

  @override
  String socialSuggestionTo(String name) {
    return 'To $name';
  }

  @override
  String get socialSuggestionWithdraw => 'Withdraw';

  @override
  String get socialSuggestionWithdrawn => 'Suggestion withdrawn';

  @override
  String get socialSuggestions => 'Suggestions';

  @override
  String get socialSuggestionsForMe => 'For me';

  @override
  String socialSuggestionsForMeCount(int count) {
    return 'For me ($count)';
  }

  @override
  String get socialSuggestionsHowTo => 'Suggest a manga from its ⋯ menu';

  @override
  String socialSuggestionsNew(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new suggestions',
      one: '1 new suggestion',
    );
    return '$_temp0';
  }

  @override
  String socialSuggestionsNewForYou(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new for you',
    );
    return '$_temp0';
  }

  @override
  String get socialSuggestionsNoneForMe => 'Nothing suggested to you yet';

  @override
  String get socialSuggestionsNoneSent => 'Nothing sent yet';

  @override
  String get socialSuggestionsNothingNew => 'Nothing new for you';

  @override
  String get socialSuggestionsSent => 'Sent';

  @override
  String get socialTierBronze => 'Bronze';

  @override
  String get socialTierDiamond => 'Diamond';

  @override
  String get socialTierGold => 'Gold';

  @override
  String get socialTierLegend => 'Legend';

  @override
  String get socialTierPlatinum => 'Platinum';

  @override
  String get socialTierSilver => 'Silver';

  @override
  String get socialTitleBingeLord => 'Binge Lord';

  @override
  String get socialTitleBingeLordRule => 'Most chapters in one day this month';

  @override
  String get socialTitleChampion => 'League Champion';

  @override
  String get socialTitleChampionRule => '1st on this month\'s board';

  @override
  String socialTitleDetailAtNight(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters at night',
      one: '1 chapter at night',
    );
    return '$_temp0';
  }

  @override
  String socialTitleDetailDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String socialTitleDetailEarly(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters early',
      one: '1 chapter early',
    );
    return '$_temp0';
  }

  @override
  String socialTitleDetailInADay(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters in a day',
      one: '1 chapter in a day',
    );
    return '$_temp0';
  }

  @override
  String socialTitleDetailPace(String duration) {
    return '$duration / ch';
  }

  @override
  String socialTitleDetailSeries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count series',
      one: '1 series',
    );
    return '$_temp0';
  }

  @override
  String get socialTitleEarlyBird => 'Early Bird';

  @override
  String get socialTitleEarlyBirdRule => 'Most chapters read 05:00–08:59';

  @override
  String get socialTitleExplorer => 'Explorer';

  @override
  String get socialTitleExplorerRule => 'Most different series this month';

  @override
  String get socialTitleGenreKing => 'Genre King';

  @override
  String get socialTitleGenreKingRule => 'Most chapters in this genre (5+)';

  @override
  String get socialTitleMarathoner => 'Marathoner';

  @override
  String get socialTitleMarathonerRule => 'Most reading time this month';

  @override
  String get socialTitleNightOwl => 'Night Owl';

  @override
  String get socialTitleNightOwlRule => 'Most chapters read 00:00–04:59';

  @override
  String get socialTitleOpen => 'Open';

  @override
  String get socialTitleSpeedReader => 'Speed Reader';

  @override
  String get socialTitleSpeedReaderRule =>
      'Fastest per chapter (20+ timed chapters)';

  @override
  String get socialTitleStreak => 'Streak Master';

  @override
  String get socialTitleStreakRule => 'Longest current streak (3+ days)';

  @override
  String get socialTitles => 'Titles';

  @override
  String socialToLevel(int xp, int level) {
    return '$xp to level $level';
  }

  @override
  String get socialToday => 'Today';

  @override
  String get socialTodayUnit => 'today';

  @override
  String get socialTopSeries => 'Top series';

  @override
  String get socialTopTier => 'Top tier — you\'re a Legend';

  @override
  String get socialTrophyCabinet => 'Trophy cabinet';

  @override
  String get socialTrophyCabinetFooter =>
      'Medals for every finished day, week and month; 🏆 for each challenge won.';

  @override
  String get socialTryAgain => 'Try again';

  @override
  String socialTugRivalAheadBy(String name, int gap) {
    return '$name is ahead by $gap — catch up!';
  }

  @override
  String socialTugRivalLeadsOnTime(String name) {
    return '$name leads on time — catch up!';
  }

  @override
  String get socialTugTied => 'Tied — make your move';

  @override
  String get socialTugWaiting => 'Waiting for a rival to join the Arena';

  @override
  String socialTugYouLeadBy(int gap) {
    return 'You lead by $gap today 🔥';
  }

  @override
  String get socialTugYouLeadOnTime => 'You lead on reading time 🔥';

  @override
  String get socialUnknownPlayer => 'Unknown player';

  @override
  String socialUpdatedAt(String time) {
    return 'Updated $time.';
  }

  @override
  String get socialVersus => 'VS';

  @override
  String get socialWaitingForRival => 'Waiting for a rival';

  @override
  String socialWeekdayShort(String weekday) {
    String _temp0 = intl.Intl.selectLogic(weekday, {
      'd1': 'Mon',
      'd2': 'Tue',
      'd3': 'Wed',
      'd4': 'Thu',
      'd5': 'Fri',
      'd6': 'Sat',
      'd7': 'Sun',
      'other': '$weekday',
    });
    return '$_temp0';
  }

  @override
  String socialXP(int xp) {
    return '$xp XP';
  }

  @override
  String socialXPEach(int xp) {
    return '+$xp XP each';
  }

  @override
  String socialXPGained(int xp) {
    return '+$xp XP';
  }

  @override
  String socialXPToLevel(int xp, int level, String name) {
    return '$xp XP to level $level · $name';
  }

  @override
  String socialXPToTier(int xp, String tier) {
    return '$xp XP to $tier';
  }

  @override
  String get socialYou => 'You';

  @override
  String get socialYourProfile => 'Your profile';

  @override
  String get socialYourRival => 'your rival';

  @override
  String get socialYourRivalTitle => 'Your rival';

  @override
  String get trackingAddTracking => 'Add tracking';

  @override
  String get trackingAfterEachChapter => 'After each chapter';

  @override
  String trackingAheadOfRead(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
      one: '1 chapter',
    );
    return '$_temp0 ahead of what\'s read here';
  }

  @override
  String trackingAlreadyTracked(int count) {
    return 'Already tracked ($count)';
  }

  @override
  String trackingAlsoRemoveFrom(String tracker) {
    return 'Also remove from $tracker';
  }

  @override
  String get trackingApiToken => 'API token';

  @override
  String get trackingAvailable => 'Available';

  @override
  String get trackingBooks => 'Books';

  @override
  String get trackingBooksFooter =>
      'Hardcover tracks books: status, rating and progress by pages. Make a personal API token on hardcover.app and paste it here; it stays in the Keychain on this device.';

  @override
  String get trackingChangeEntry => 'Change entry';

  @override
  String trackingChapters(int read) {
    return 'Chapters $read';
  }

  @override
  String trackingChaptersOfTotal(int read, int total) {
    return 'Chapters $read / $total';
  }

  @override
  String trackingChaptersShort(int count) {
    return '$count ch';
  }

  @override
  String get trackingComingSoon => 'Coming soon';

  @override
  String get trackingComingSoonFooter =>
      'Shikimori and Bangumi need their own app registration; Komga, Kavita and Suwayomi track your own servers.';

  @override
  String trackingComingSoonLabel(String tracker) {
    return '$tracker, coming soon';
  }

  @override
  String get trackingConfirm => 'Confirm';

  @override
  String trackingConfirmAllStrong(int count) {
    return 'Confirm all strong matches ($count)';
  }

  @override
  String get trackingConnected => 'Connected';

  @override
  String get trackingConnectedFooter =>
      'Progress is sent to trackers automatically when you finish a chapter.';

  @override
  String trackingCouldntRefreshFrom(String trackers) {
    return 'Couldn\'t refresh from $trackers.';
  }

  @override
  String trackingEverySeriesTracked(String tracker) {
    return 'Every series is tracked on $tracker.';
  }

  @override
  String get trackingFewerChapters => 'Fewer chapters';

  @override
  String get trackingFinishInBrowser => 'Finish the login in your browser';

  @override
  String get trackingFinished => 'Finished';

  @override
  String get trackingGetTokenOnHardcover => 'Get your token on hardcover.app';

  @override
  String get trackingGetYourToken => 'Get your token';

  @override
  String get trackingHardcoverCaption =>
      'Hardcover tracks books: status, rating and progress by pages. Make a personal API token on hardcover.app and paste it here; it stays in the secure storage on this device.';

  @override
  String get trackingHardcoverTokenFooter =>
      'Hardcover opens its key form with read:me, read:library, write:library and read:catalog ticked. Make the token, copy it and paste it below.';

  @override
  String get trackingImportAdded => 'Added';

  @override
  String get trackingImportAlreadyThere => 'Already in your library';

  @override
  String trackingImportCount(int count) {
    return 'Import $count';
  }

  @override
  String get trackingImportDone => 'Done';

  @override
  String trackingImportErrorAnime(String tracker, String error) {
    return '$tracker anime: $error';
  }

  @override
  String trackingImportErrorList(String tracker, String error) {
    return '$tracker list: $error';
  }

  @override
  String trackingImportErrorManga(String tracker, String error) {
    return '$tracker manga: $error';
  }

  @override
  String get trackingImportFooter =>
      'Manga are added from the first source (pinned first) with a matching title, anime from AniList, movies and shows from Trakt or Simkl, each in its status category and linked to the tracker. Titles already in your library are only linked; nothing is removed. It keeps going while you use the app.';

  @override
  String get trackingImportFromTrackers => 'Import from trackers';

  @override
  String get trackingImportKindAnime => 'Anime';

  @override
  String get trackingImportKindManga => 'Manga';

  @override
  String get trackingImportKindMovies => 'Movies';

  @override
  String get trackingImportKindShows => 'TV shows';

  @override
  String get trackingImportLinked => 'Linked';

  @override
  String get trackingImportListsEmpty => 'Your tracker lists are empty.';

  @override
  String get trackingImportLoadLists => 'Load my lists';

  @override
  String trackingImportLoading(String name) {
    return 'Loading $name…';
  }

  @override
  String get trackingImportLogIn =>
      'Log in to AniList, MyAnimeList, Trakt or Simkl in Settings → Tracking to import your lists.';

  @override
  String get trackingImportNotFound => 'Not found';

  @override
  String trackingImportProgress(int current, int total) {
    return 'Importing $current of $total';
  }

  @override
  String trackingImportSearchManually(String kind) {
    return '$kind · Search manually';
  }

  @override
  String get trackingImportStop => 'Stop';

  @override
  String get trackingKavitaCaption =>
      'Your Kavita server keeps your reading progress. Use the API address and key from your Kavita profile.';

  @override
  String get trackingKitsuCaption =>
      'Log in with your Kitsu email and password.';

  @override
  String get trackingKomgaCaption =>
      'Your Komga server keeps your reading progress. Titles from your Komga source link to it.';

  @override
  String trackingLinkLibraryMessage(String tracker) {
    return 'Find the series in your library on $tracker and link them in a few taps.';
  }

  @override
  String trackingLinkLibraryTitle(String tracker) {
    return 'Link your library to $tracker?';
  }

  @override
  String trackingLinkSeriesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Link $count series',
    );
    return '$_temp0';
  }

  @override
  String trackingLinkStrongMatches(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Link $count strong matches to the tracker?',
    );
    return '$_temp0';
  }

  @override
  String trackingLinkStrongMatchesTo(int count, String tracker) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Link $count strong matches to $tracker?',
    );
    return '$_temp0';
  }

  @override
  String trackingLinkStrongMessage(int threshold) {
    return 'Each series is linked to its best match ($threshold % or more), as adding tracking by hand does. Progress read here is sent when it\'s ahead.';
  }

  @override
  String trackingLinkTo(String tracker) {
    return 'Link to $tracker';
  }

  @override
  String get trackingLinked => 'Linked';

  @override
  String trackingLinkingProgress(int done, int total) {
    return 'Linking $done of $total';
  }

  @override
  String get trackingLogIn => 'Log in';

  @override
  String get trackingLogInFromSettings => 'Log in from Settings → Tracking';

  @override
  String get trackingLogInToATracker => 'Log in to a tracker';

  @override
  String get trackingLogInToATrackerMessage =>
      'Then every series in your library can be matched to its entry there in a few taps.';

  @override
  String get trackingLogInToHardcover => 'Log in to Hardcover';

  @override
  String get trackingLogInToLink =>
      'Log in to a tracker from Settings → Tracking to link this title.';

  @override
  String get trackingLogOut => 'Log out';

  @override
  String get trackingLogOutHardcoverMessage =>
      'Linked books stay linked here, but stop syncing until you log in again.';

  @override
  String get trackingLogOutMessage =>
      'Linked series stay linked here, but stop syncing until you log in again.';

  @override
  String trackingLogOutOf(String tracker) {
    return 'Log out of $tracker?';
  }

  @override
  String get trackingLogOutOfHardcover => 'Log out of Hardcover?';

  @override
  String get trackingLoggedIn => 'Logged in';

  @override
  String trackingLoggedInAs(String account) {
    return 'Logged in as $account';
  }

  @override
  String trackingLoggedInDot(String account) {
    return 'Logged in · $account';
  }

  @override
  String get trackingLoginExpired =>
      'Login expired. Log in again from Settings → Tracking';

  @override
  String get trackingLoginExpiredShort => 'Login expired · log in again';

  @override
  String get trackingMangaUpdatesCaption =>
      'Log in with your MangaUpdates account.';

  @override
  String get trackingManual => 'Manual';

  @override
  String get trackingMarkRead => 'Mark read';

  @override
  String get trackingMarkReadFromTrackers => 'Mark chapters read from trackers';

  @override
  String trackingMarkUpToAsRead(String chapter) {
    return 'Mark chapters up to $chapter as read';
  }

  @override
  String trackingMarkedReadAsk(String chapter) {
    return 'Update trackers to chapter $chapter?';
  }

  @override
  String trackingMarkedReadFrom(int count, String tracker) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
      one: '1 chapter',
    );
    return 'Marked $_temp0 read from $tracker';
  }

  @override
  String trackingMarkedReadFromTrackers(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
      one: '1 chapter',
    );
    return 'Marked $_temp0 read from trackers';
  }

  @override
  String trackingMarkedUpTo(int count, String chapter) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
      one: '1 chapter',
    );
    return 'Marked $_temp0 up to $chapter as read';
  }

  @override
  String get trackingMoreChapters => 'More chapters';

  @override
  String trackingNeedsTracker(int count) {
    return 'Needs a tracker ($count)';
  }

  @override
  String trackingNoAccountSignUp(String tracker) {
    return 'No account? Sign up on $tracker';
  }

  @override
  String get trackingNoMatchFound => 'No match found';

  @override
  String get trackingNoResults => 'No results';

  @override
  String get trackingNotLoggedIn => 'Not logged in';

  @override
  String get trackingNotNow => 'Not now';

  @override
  String get trackingNovelFooter =>
      'Novels track on AniList and MyAnimeList, books on Hardcover. Chapters you finish are sent forward only.';

  @override
  String get trackingNovelLogIn =>
      'Log in to AniList, MyAnimeList or Hardcover to track this novel.';

  @override
  String get trackingNovelSitePageUnavailable => 'This page can\'t be opened.';

  @override
  String get trackingNovelSites => 'Novel sites';

  @override
  String get trackingNovelSitesFooter =>
      'Novel Updates and NovelList have no app login: you log in on the site\'s own page, and only its session stays in secure storage on this device. Chapters you read are sent one request at a time.';

  @override
  String get trackingNovelSitesLogOutMessage =>
      'Linked novels stay linked here, but stop syncing until you log in again.';

  @override
  String get trackingOpenSettings => 'Open tracking settings';

  @override
  String get trackingOtherResults => 'Other results';

  @override
  String get trackingPasteToken => 'Paste token';

  @override
  String get trackingPause => 'Pause';

  @override
  String trackingPercentMatch(int score) {
    return '$score percent match';
  }

  @override
  String get trackingReceiving => 'Receiving';

  @override
  String get trackingReceivingFooter =>
      'Status, score, progress and dates changed on a tracker\'s website show here when a series or its tracking opens. When a tracker is further along, Ask offers to mark the chapters read on the series page.';

  @override
  String get trackingRefreshOnLibraryUpdate =>
      'Refresh tracking on library update';

  @override
  String get trackingRemoveHereOnly => 'Remove here only';

  @override
  String get trackingResumeSearching => 'Resume searching';

  @override
  String get trackingScore => 'Score';

  @override
  String get trackingScoreFormat => 'Score format';

  @override
  String get trackingSearchEllipsis => 'Search…';

  @override
  String get trackingSearchPlaceholder => 'Search';

  @override
  String get trackingSearchTitlePlaceholder => 'Title';

  @override
  String trackingSearchTracker(String tracker) {
    return 'Search $tracker';
  }

  @override
  String get trackingSearching => 'Searching…';

  @override
  String trackingSearchingProgress(String tracker, int done, int total) {
    return 'Searching $tracker · $done of $total';
  }

  @override
  String get trackingSending => 'Sending';

  @override
  String get trackingSetFinishedDate => 'Set finished date';

  @override
  String get trackingSetStartedDate => 'Set started date';

  @override
  String trackingShowSkipped(int count) {
    return 'Show skipped ($count)';
  }

  @override
  String get trackingSkip => 'Skip';

  @override
  String get trackingSkipped => 'Skipped';

  @override
  String get trackingStarted => 'Started';

  @override
  String get trackingStatus => 'Status';

  @override
  String trackingSummarySeries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count series',
    );
    return '$_temp0';
  }

  @override
  String trackingSummarySkipped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count skipped',
    );
    return '$_temp0';
  }

  @override
  String trackingSummaryToCheck(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count to check',
    );
    return '$_temp0';
  }

  @override
  String trackingSummaryTracked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tracked',
    );
    return '$_temp0';
  }

  @override
  String get trackingSuwayomiCaption =>
      'Your Suwayomi server keeps your reading progress. Titles from your Suwayomi source link to it.';

  @override
  String get trackingSync => 'Sync';

  @override
  String get trackingSyncMyScore => 'Sync my score with trackers';

  @override
  String get trackingTitle => 'Tracking';

  @override
  String trackingTitleNotOnServer(String tracker) {
    return 'This title isn\'t on your $tracker server.';
  }

  @override
  String get trackingTokenExpired => 'Token expired · paste a new one';

  @override
  String get trackingTrackLibraryFooter =>
      'Find every library series on a tracker and link them in a few taps.';

  @override
  String get trackingTrackYourLibrary => 'Track your library';

  @override
  String trackingTrackerAhead(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
      one: '1 chapter',
    );
    return 'Your tracker is $_temp0 ahead of what\'s read here.';
  }

  @override
  String trackingTrackerIsAtChapter(String tracker, String chapter) {
    return '$tracker is at chapter $chapter';
  }

  @override
  String get trackingTrackers => 'Trackers';

  @override
  String get trackingTrackersFooter =>
      'Log in to keep your reading progress, scores and dates in sync.';

  @override
  String get trackingTryAgain => 'Try again';

  @override
  String get trackingUnlink => 'Unlink';

  @override
  String get trackingUnskip => 'Unskip';

  @override
  String get trackingUpdateAfterReading => 'Update progress after reading';

  @override
  String get trackingUpdateAfterWatching => 'Update trackers after watching';

  @override
  String get trackingUpdateWhenMarking =>
      'Update progress when marking chapters read';

  @override
  String get trackingWaitingToSearch => 'Waiting to search…';

  @override
  String trackingYourTrackerIsAtChapter(String chapter) {
    return 'Your tracker is at chapter $chapter';
  }

  @override
  String translationAboutSize(String size) {
    return 'about $size';
  }

  @override
  String get translationAccuracy => 'Accuracy';

  @override
  String get translationAccuracyBest => 'Best';

  @override
  String get translationAccuracyFaster => 'Faster';

  @override
  String get translationAdd => 'Add';

  @override
  String get translationAddKey => 'Add a key';

  @override
  String get translationApiKey => 'API key';

  @override
  String get translationAppleDeviceNotEligible =>
      'This device can\'t run Apple Intelligence';

  @override
  String get translationAppleDownloadNeeded => 'Download needed';

  @override
  String get translationAppleIntelligence => 'Apple Intelligence';

  @override
  String get translationAppleIntelligenceOff =>
      'Turn on Apple Intelligence in Settings';

  @override
  String get translationAppleModelNotReady => 'The model is still downloading';

  @override
  String get translationAppleModelNote =>
      'Runs on this iPhone. Nothing leaves it.';

  @override
  String get translationAppleNeedsIos18 => 'Needs iOS 18';

  @override
  String get translationAppleNeedsIos26 => 'Needs iOS 26';

  @override
  String get translationApplePairUnsupported =>
      'This language pair isn\'t offered';

  @override
  String get translationAppleReady => 'Ready';

  @override
  String get translationAppleTranslation => 'Apple Translation';

  @override
  String get translationAppleTranslationNote =>
      'Runs on this iPhone. Languages download once.';

  @override
  String get translationAppleUnavailable =>
      'Apple Intelligence isn\'t available';

  @override
  String get translationBaseUrl => 'Base URL';

  @override
  String get translationBlurPages => 'Blur pages until translated';

  @override
  String get translationBooksAhead => 'Paragraphs ahead';

  @override
  String translationBooksAheadCount(int count) {
    return 'Translate $count paragraphs ahead';
  }

  @override
  String get translationBooksBoth => 'Side by side';

  @override
  String get translationBooksHeader => 'Books';

  @override
  String get translationBooksOriginal => 'Original';

  @override
  String get translationBooksRow => 'Books';

  @override
  String get translationBooksRowHint => 'Show translation, original or both';

  @override
  String get translationBooksShow => 'Show';

  @override
  String get translationBooksTranslated => 'Translated';

  @override
  String get translationCacheHeader => 'Cache';

  @override
  String translationCacheSize(String size) {
    return '$size · subtitles, chapters and pages';
  }

  @override
  String get translationCapitals => 'Capitals';

  @override
  String get translationCapitalsAlways => 'Always';

  @override
  String get translationCapitalsNever => 'Never';

  @override
  String get translationChange => 'Change';

  @override
  String get translationClearCache => 'Clear translations';

  @override
  String get translationClearCacheConfirm => 'Clear all translations?';

  @override
  String get translationColours => 'Colours';

  @override
  String get translationColoursPage => 'Match the page';

  @override
  String get translationColoursPageHint =>
      'Text, outline and balloon from the page';

  @override
  String get translationColoursPlain => 'Black and white';

  @override
  String get translationColoursPlainHint =>
      'Black or white text by the balloon\'s brightness, no outline';

  @override
  String get translationDefaults => 'Defaults';

  @override
  String translationDeleteLanguage(String language) {
    return 'Delete $language';
  }

  @override
  String get translationDetect => 'Detect';

  @override
  String get translationDeviceNote => 'Runs on this device. Nothing leaves it.';

  @override
  String get translationDoneMessage => 'Translation ready';

  @override
  String get translationDownloadButton => 'Download';

  @override
  String get translationDownloadLanguage => 'Download a language';

  @override
  String translationDownloadSize(String size) {
    return 'Download · $size';
  }

  @override
  String translationDownloadedSize(String size) {
    return 'Downloaded · $size';
  }

  @override
  String translationDownloading(String language) {
    return 'Downloading $language…';
  }

  @override
  String get translationDownloadingShort => 'Downloading…';

  @override
  String get translationEngineDevice =>
      'Nothing leaves this device. Quality depends on the language pair.';

  @override
  String get translationEngineKey =>
      'Uses your own key. Billed by your provider.';

  @override
  String get translationEngineOnline =>
      'Free, with Google. Only the text you translate is sent.';

  @override
  String get translationEngineTitle => 'Engine';

  @override
  String get translationEngines => 'Engines';

  @override
  String get translationErrorAuth =>
      'The key was refused. Check it in Settings > Translation.';

  @override
  String get translationErrorBadReply =>
      'The translation service sent a reply that couldn\'t be read.';

  @override
  String get translationErrorNetwork =>
      'Couldn\'t reach the translation service. Check your connection.';

  @override
  String get translationErrorRateLimited =>
      'The translation service says too many requests. Wait a moment, or try another way.';

  @override
  String get translationErrorUnavailable =>
      'The language model couldn\'t be downloaded.';

  @override
  String get translationErrorUnsupported =>
      'This way of translating doesn\'t support the chosen languages.';

  @override
  String get translationFontClean => 'Clean';

  @override
  String get translationFontComic => 'Comic';

  @override
  String get translationFontNarrow => 'Narrow';

  @override
  String get translationFontSerif => 'Serif';

  @override
  String get translationFreeKeyHint => 'Free keys are available';

  @override
  String get translationFrom => 'From';

  @override
  String get translationGetKey => 'Get a key';

  @override
  String get translationKeyFreeTier => 'Has a free tier';

  @override
  String get translationKeyGoogleFree => 'Google · has a free tier';

  @override
  String get translationKeyGroq => 'Has a free tier, very fast';

  @override
  String get translationKeyLocal => 'A model on your computer, no key needed';

  @override
  String translationKeyNote(String provider) {
    return 'The text goes to $provider with your key.';
  }

  @override
  String get translationKeyOpenRouter => 'Many models, one key';

  @override
  String get translationKeyOther => 'Any OpenAI-compatible server';

  @override
  String get translationKeyOtherName => 'Other';

  @override
  String translationKeySaved(String last) {
    return 'Key saved ($last)';
  }

  @override
  String translationKeyTitle(String provider) {
    return '$provider key';
  }

  @override
  String get translationKeysAddHeader => 'Add a key';

  @override
  String translationKeysAdded(int count) {
    return '$count added';
  }

  @override
  String get translationKeysAddedHeader => 'Added';

  @override
  String get translationKeysFooter =>
      'Keys stay in secure storage on this device. They are never in backups or synced.';

  @override
  String get translationKeysIntro =>
      'Use your own key: translations follow the story better. Keys stay on this device, never in backups or sync.';

  @override
  String get translationKeysRowHint => 'Claude, Gemini, OpenAI and more';

  @override
  String get translationLanguageSearch => 'Search languages';

  @override
  String get translationLanguagesHeader => 'Languages';

  @override
  String get translationLanguagesQuickHeader => 'Languages: quick, small';

  @override
  String get translationLettering => 'Lettering';

  @override
  String get translationLetteringLikeOriginal => 'like the original';

  @override
  String get translationLetteringPageColours => 'page colours';

  @override
  String get translationLetteringPlain => 'black and white';

  @override
  String translationLetteringSummary(String font, String size, String colours) {
    return '$font · $size · $colours';
  }

  @override
  String get translationLikeOriginal => 'Like the original';

  @override
  String get translationMangaAhead => 'Pages ahead';

  @override
  String translationMangaAheadCount(int count) {
    return 'Translate $count pages ahead';
  }

  @override
  String get translationMangaBlur => 'Blur until translated';

  @override
  String get translationMangaCaseAuto => 'Automatic';

  @override
  String get translationMangaCaseNormal => 'Normal';

  @override
  String get translationMangaCaseUpper => 'UPPERCASE';

  @override
  String get translationMangaFont => 'Font';

  @override
  String get translationMangaFontDefault => 'Default';

  @override
  String get translationMangaHeader => 'Pictures';

  @override
  String get translationMangaMinConfidence => 'Minimum confidence';

  @override
  String get translationMangaOcr => 'Reading quality';

  @override
  String get translationMangaOcrAccurate => 'Accurate';

  @override
  String get translationMangaOcrFast => 'Fast';

  @override
  String get translationMangaRow => 'Manga & comics';

  @override
  String get translationMangaRowHint => 'Lettering, colours and reading';

  @override
  String get translationMangaShowOriginal => 'Show the original page';

  @override
  String get translationMangaTextCase => 'Letter case';

  @override
  String get translationModeDevice => 'On device';

  @override
  String get translationModeKey => 'My AI key';

  @override
  String get translationModeOnline => 'Online';

  @override
  String get translationModel => 'Model';

  @override
  String translationModelCellularMessage(String name, String size) {
    return '$name is $size. Downloading it over mobile data may use your plan\'s data.';
  }

  @override
  String get translationModelCellularTitle => 'Download over mobile data?';

  @override
  String get translationModelChecking => 'Checking the download…';

  @override
  String translationModelDelete(String name) {
    return 'Delete $name';
  }

  @override
  String translationModelDeleteMessage(String size) {
    return 'This frees $size. You can download it again later.';
  }

  @override
  String get translationModelDeleteTitle => 'Delete this model?';

  @override
  String translationModelDownloadingName(String name) {
    return 'Downloading $name';
  }

  @override
  String get translationModelFailedCheck =>
      'The downloaded file was damaged, so it was deleted. Try again.';

  @override
  String get translationModelFailedNetwork =>
      'The download stopped. Check the connection and try again.';

  @override
  String get translationModelFailedServer =>
      'The server did not send the model. Try again later.';

  @override
  String get translationModelFailedStorage =>
      'There is not enough space for the model.';

  @override
  String get translationModelInUse => 'In use';

  @override
  String translationModelNeedsMemory(int gb) {
    return 'Needs a device with $gb GB of memory';
  }

  @override
  String translationModelProgress(String done, String total) {
    return '$done of $total';
  }

  @override
  String get translationModelSystemAction => 'Use the system languages instead';

  @override
  String get translationModelUse => 'Use';

  @override
  String translationModelUseAction(String name) {
    return 'Use $name';
  }

  @override
  String get translationModelsFooter =>
      'Bigger models translate better but take more space, use more memory and run slower. A model uses about its own size in memory while translating.';

  @override
  String get translationModelsHeader => 'AI model: best quality offline';

  @override
  String get translationModelsUnavailable =>
      'This device can\'t run AI models. The languages below still work offline.';

  @override
  String get translationMyKeys => 'My AI keys';

  @override
  String get translationNeedsFile =>
      'Load or pick a subtitle file first. Embedded tracks can\'t be translated yet.';

  @override
  String translationNeedsKeyFirst(String provider) {
    return 'Add a key for $provider first';
  }

  @override
  String get translationNoModels =>
      'No languages downloaded yet. They download the first time you translate.';

  @override
  String get translationNoTextFound => 'No text found on this page';

  @override
  String get translationNotTranslated => 'Not translated';

  @override
  String get translationNothingUntilAsked =>
      'Nothing is translated until you ask, from the player, a book or a page.';

  @override
  String translationOnDeviceCount(int count, String size) {
    return '$count · $size';
  }

  @override
  String get translationOnDeviceFooterAndroid =>
      'Google ML Kit keeps these, shared by the apps on this device that use it. Tap a downloaded language to delete it.';

  @override
  String get translationOnDeviceFooterIos =>
      'Tap a downloaded language to delete it.';

  @override
  String get translationOnDeviceHeader => 'On device';

  @override
  String get translationOnDeviceIntro =>
      'Downloaded languages work without internet. Nothing leaves this device.';

  @override
  String get translationOnDeviceIntroModels =>
      'Downloaded languages and models work without internet. Nothing leaves this device.';

  @override
  String get translationOnDeviceRow => 'On-device languages';

  @override
  String get translationOnDeviceRowHint => 'Work offline once downloaded';

  @override
  String get translationOnDeviceTitle => 'On device';

  @override
  String get translationOnlineNote => 'The text goes to Google; nothing else.';

  @override
  String get translationOtherHint =>
      'OpenRouter, Groq, DeepSeek, Ollama, LM Studio';

  @override
  String get translationOtherProvider => 'Other (OpenAI-compatible)';

  @override
  String get translationPickModel => 'Pick from the provider\'s list';

  @override
  String get translationPreviewLettered => 'Preview';

  @override
  String get translationPreviewOriginal => 'Original';

  @override
  String get translationPreviewSample => 'Nice weather today, isn\'t it?';

  @override
  String translationProgress(int done, int total) {
    return '$done of $total';
  }

  @override
  String get translationReading => 'Reading';

  @override
  String get translationRemoveKey => 'Remove key';

  @override
  String get translationRetranslateChapter => 'Retranslate chapter';

  @override
  String get translationRetranslatePage => 'Retranslate page';

  @override
  String get translationSaveWithDownloads =>
      'Keep translated subtitles with downloads';

  @override
  String get translationSelectWhenReady =>
      'Show the translation when the first minutes are ready';

  @override
  String get translationSettingsMenu => 'Translation settings';

  @override
  String get translationShowOriginalRow => 'Show original';

  @override
  String get translationShowTranslation => 'Show translation';

  @override
  String get translationSize => 'Size';

  @override
  String get translationSizeLarge => 'Large';

  @override
  String get translationSizeMedium => 'Medium';

  @override
  String get translationSizeSmall => 'Small';

  @override
  String get translationSkipUnsure => 'Skip text it isn\'t sure about';

  @override
  String get translationSkipUnsureHint =>
      'Leaves sound effects and signs alone';

  @override
  String get translationSourceLanguage => 'Translate from';

  @override
  String get translationStartAtPosition => 'Start at the current position';

  @override
  String get translationStop => 'Stop';

  @override
  String get translationStopTranslating => 'Stop translating';

  @override
  String get translationStorage => 'Storage';

  @override
  String get translationSubtitleSaved =>
      'Translated subtitles saved with the download';

  @override
  String get translationSubtitlesHeader => 'Subtitles';

  @override
  String get translationSubtitlesRow => 'Subtitles';

  @override
  String get translationSubtitlesRowHint => 'Translated track in the player';

  @override
  String get translationThisPage => 'This page';

  @override
  String get translationTitle => 'Translation';

  @override
  String get translationTo => 'To';

  @override
  String translationTrackName(String language) {
    return '$language (translated)';
  }

  @override
  String get translationTranslate => 'Translate';

  @override
  String get translationTranslateChapter => 'Translate chapter';

  @override
  String get translationTranslateChapterPages => 'Translate chapter pages';

  @override
  String get translationTranslateEllipsis => 'Translate…';

  @override
  String get translationTranslateInto => 'Translate into';

  @override
  String get translationTranslatePage => 'Translate this page';

  @override
  String get translationTranslateWith => 'Translate with';

  @override
  String get translationTranslating => 'Translating…';

  @override
  String translationTranslatingPage(int page) {
    return 'Translating page $page…';
  }

  @override
  String get translationTryAnother => 'Try another way';

  @override
  String translationTvDetectHint(String track) {
    return 'Subtitle track: $track';
  }

  @override
  String get translationTvFooter =>
      'My AI key and On device are set up in Settings on the TV or synced from your phone · Back closes';

  @override
  String get translationTvTitle => 'Translate subtitles';

  @override
  String translationUpTo(String time) {
    return 'Translated up to $time';
  }

  @override
  String translationUpToPage(int n) {
    return 'Translated up to page $n';
  }

  @override
  String translationUpToParagraph(int n) {
    return 'Translated up to paragraph $n';
  }

  @override
  String get translationWhatToTranslate => 'What to translate';

  @override
  String get translationWholeChapter => 'Whole chapter';

  @override
  String get tvBrowseSources => 'Browse sources';

  @override
  String get tvClear => 'Clear';

  @override
  String get tvContinueWatching => 'Continue watching';

  @override
  String get tvDetails => 'Details';

  @override
  String get tvFeatured => 'Featured';

  @override
  String get tvHomeEmpty =>
      'Nothing here yet. Add sources or turn on a mode in Settings.';

  @override
  String tvHoursMinutesLeft(int hours, String minutes) {
    return '${hours}h ${minutes}m left';
  }

  @override
  String get tvLibraryEmpty =>
      'Nothing here yet. Open a title and choose Add to library: it shows up here.';

  @override
  String get tvLibraryRow => 'Library';

  @override
  String tvMinutesLeft(int minutes) {
    return '${minutes}m left';
  }

  @override
  String get tvMoviesEmpty => 'Nothing here yet. Add a source in Sources.';

  @override
  String get tvNoResults => 'No results.';

  @override
  String get tvNothingHereYet => 'Nothing here yet.';

  @override
  String get tvOpenPage => 'Open page';

  @override
  String get tvPlay => 'Play';

  @override
  String get tvPopularMovies => 'Popular movies';

  @override
  String get tvPopularShows => 'Popular shows';

  @override
  String get tvRecentSearches => 'Recent searches';

  @override
  String get tvRecommendedForYou => 'Recommended for you';

  @override
  String get tvRemoveFromContinue => 'Remove from Continue watching';

  @override
  String get tvSearchEverything => 'Everything';

  @override
  String get tvSearchHint => 'Search';

  @override
  String get tvSearchOkToEdit => 'OK to edit';

  @override
  String tvStreamCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count streams',
      one: '1 stream',
    );
    return '$_temp0';
  }

  @override
  String get tvThisSeason => 'This season';

  @override
  String get tvTopRatedMovies => 'Top rated movies';

  @override
  String get tvTrendingNow => 'Trending now';

  @override
  String get tvVoiceSearch => 'Search by voice';

  @override
  String get tvWatchFrom => 'Watch from';

  @override
  String get tvYourAnime => 'Your anime';

  @override
  String get tvYourManga => 'Your manga';

  @override
  String get tvYourShows => 'Your shows';

  @override
  String updateErrorsBanner(int count) {
    return '$count couldn\'t update';
  }

  @override
  String get updateErrorsEmptyDetail => 'Every title updated.';

  @override
  String updateErrorsEmptyDetailWhen(String last) {
    return 'Every title updated. $last.';
  }

  @override
  String get updateErrorsEmptyTitle => 'No errors in the last update';

  @override
  String get updateErrorsFooter =>
      'Not found on its source? Open the title and use Migrate to move it to another source.';

  @override
  String updateErrorsHeadline(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count titles couldn\'t update',
      one: '1 title couldn\'t update',
    );
    return '$_temp0';
  }

  @override
  String updateErrorsLastUpdate(String when) {
    return 'Last update $when';
  }

  @override
  String updateErrorsMenuCount(int count) {
    return 'Update errors ($count)';
  }

  @override
  String get updateErrorsMigrate => 'Migrate';

  @override
  String get updateErrorsOpen => 'Open';

  @override
  String get updateErrorsReasonNetwork => 'Network error';

  @override
  String get updateErrorsReasonNoResponse => 'Source didn\'t respond';

  @override
  String get updateErrorsReasonNotFound => 'Title not found on source';

  @override
  String get updateErrorsReasonOther => 'Couldn\'t update';

  @override
  String get updateErrorsReasonSourceMissing => 'Source not installed';

  @override
  String get updateErrorsRetry => 'Retry';

  @override
  String get updateErrorsRetryAll => 'Retry all';

  @override
  String get updateErrorsTitle => 'Update errors';

  @override
  String get updateErrorsView => 'View';

  @override
  String get widgetLocked => 'Widget not available when app lock is enabled';

  @override
  String get widgetNoRecentUpdates => 'No recent updates';
}
