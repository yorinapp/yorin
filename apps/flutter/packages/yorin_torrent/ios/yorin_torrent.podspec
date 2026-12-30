#
# yorin_torrent: the torrent engine (apps/ios/TorrentCore, Rust) as a static xcframework the app links.
# Build it first: tool/build-ios.sh (see ../README.md). Dart reaches it through DynamicLibrary.process().
#
Pod::Spec.new do |s|
  s.name             = 'yorin_torrent'
  s.version          = '0.1.0'
  s.summary          = 'Torrent streaming engine for Yorin.'
  s.description      = 'The Rust torrent engine of Yorin for iOS (YorinTorrent.xcframework) for the Flutter app.'
  s.homepage         = 'https://yorin.app'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Yorin' => 'yorinapp@users.noreply.github.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform = :ios, '17.0'

  # Written by tool/build-ios.sh. The app links the slice for the SDK it builds for, so both slices must be there: an
  # xcframework left by `build-ios.sh sim` has no device slice and a device build fails with "Library
  # 'yorin_torrent_core' not found". When a slice is missing, `pod install` (run by `flutter build ios`) builds both
  # (cargo is incremental), and fails with a pointer to the script if that doesn't work.
  framework = File.join(__dir__, 'Frameworks', 'YorinTorrent.xcframework')
  slice_libs = %w[ios-arm64 ios-arm64-simulator].map { |id| File.join(framework, id, 'libyorin_torrent_core.a') }
  unless slice_libs.all? { |lib| File.exist?(lib) }
    script = File.expand_path(File.join(__dir__, '..', 'tool', 'build-ios.sh'))
    Pod::UI.puts "yorin_torrent: building YorinTorrent.xcframework (device and simulator) with #{script}"
    unless system(script, 'ios', 'sim') && slice_libs.all? { |lib| File.exist?(lib) }
      raise "yorin_torrent: #{framework} needs the ios-arm64 and ios-arm64-simulator slices. " \
            "Run apps/flutter/packages/yorin_torrent/tool/build-ios.sh (no arguments) first."
    end
  end
  s.vendored_frameworks = 'Frameworks/YorinTorrent.xcframework'
  s.static_framework = true
  # The Rust engine opens sockets through Network.framework (and Security, SystemConfiguration for TLS and proxies),
  # like apps/ios/project.yml links them for the native app.
  s.frameworks = 'Network', 'Security', 'SystemConfiguration'
  s.libraries = 'c++'

  # The app itself keeps the C API: ios/Runner/YorinTorrentKeep.h, called from AppDelegate, references every
  # function, so the linker takes them from -l"yorin_torrent_core" for Dart's dlsym. (Classes/yorin_torrent_keep.c
  # can't: -ObjC loads no C-only object file, and Xcode doesn't always build this target before Runner links.)
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386 x86_64',
    'OTHER_LDFLAGS' => '$(inherited) -lc++',
  }
  # The app links -l"yorin_torrent_core" from PODS_XCFRAMEWORKS_BUILD_DIR, which this pod's [CP] Copy XCFrameworks
  # phase fills. Runner reaches the pods only through the implicit Pods_Runner.framework link, so a clean build
  # can link Runner before that phase has run. The xcframework's own slice for the SDK is searched after it, so the
  # library is always found.
  slices = '${PODS_ROOT}/../.symlinks/plugins/yorin_torrent/ios/Frameworks/YorinTorrent.xcframework'
  s.user_target_xcconfig = {
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386 x86_64',
    'YORIN_TORRENT_SLICE[sdk=iphoneos*]' => "#{slices}/ios-arm64",
    'YORIN_TORRENT_SLICE[sdk=iphonesimulator*]' => "#{slices}/ios-arm64-simulator",
    'LIBRARY_SEARCH_PATHS' => '"${YORIN_TORRENT_SLICE}"',
    # Release strips every symbol by default; keep the global ones so DynamicLibrary.process() still finds them
    # (Flutter's FFI guide for iOS static libraries).
    'STRIP_STYLE' => 'non-global',
  }
end
