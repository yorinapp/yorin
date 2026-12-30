#
# yorin_llama: llama.cpp (llama.xcframework, built from the pinned official source by tool/build-ios.sh) and the small
# C API in ../src, as a framework the app links. Dart opens yorin_llama.framework/yorin_llama.
#
Pod::Spec.new do |s|
  s.name             = 'yorin_llama'
  s.version          = '0.1.0'
  s.summary          = 'On-device AI models (llama.cpp) for Yorin.'
  s.description      = 'llama.cpp and a small C API for translating with on-device models in Yorin.'
  s.homepage         = 'https://yorin.app'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Yorin' => 'yorinapp@users.noreply.github.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform = :ios, '17.0'

  framework = File.join(__dir__, 'Frameworks', 'llama.xcframework')
  unless File.exist?(framework)
    raise "yorin_llama: #{framework} is missing. Run apps/flutter/packages/yorin_llama/tool/build-ios.sh first."
  end
  s.vendored_frameworks = 'Frameworks/llama.xcframework'
  s.frameworks = 'Metal', 'Accelerate', 'Foundation'
  s.libraries = 'c++'
  tag = File.read(File.join(__dir__, '..', 'tool', 'llama-version.env'))[/YORIN_LLAMA_TAG=(\S+)/, 1]

  slices = '${PODS_TARGET_SRCROOT}/Frameworks/llama.xcframework'
  # The pod's own framework calls llama.cpp, so it links llama.framework itself (CocoaPods only links a vendored
  # framework into the app), from the slice for the SDK.
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'YORIN_LLAMA_SLICE[sdk=iphoneos*]' => "#{slices}/ios-arm64",
    'YORIN_LLAMA_SLICE[sdk=iphonesimulator*]' => "#{slices}/ios-arm64_x86_64-simulator",
    'FRAMEWORK_SEARCH_PATHS' => '$(inherited) "${YORIN_LLAMA_SLICE}"',
    'OTHER_LDFLAGS' => '$(inherited) -framework llama',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386 x86_64',
    'GCC_PREPROCESSOR_DEFINITIONS' => "$(inherited) YORIN_LLAMA_TAG=\\\"#{tag}\\\"",
  }
  # The app links -framework llama from PODS_XCFRAMEWORKS_BUILD_DIR, which this pod's [CP] Copy XCFrameworks phase
  # fills; a clean build can link Runner before that phase has run (as with yorin_torrent). The xcframework's own
  # slice for the SDK is searched after it, so the framework is always found.
  app_slices = '${PODS_ROOT}/../.symlinks/plugins/yorin_llama/ios/Frameworks/llama.xcframework'
  s.user_target_xcconfig = {
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386 x86_64',
    'YORIN_LLAMA_SLICE[sdk=iphoneos*]' => "#{app_slices}/ios-arm64",
    'YORIN_LLAMA_SLICE[sdk=iphonesimulator*]' => "#{app_slices}/ios-arm64_x86_64-simulator",
    'FRAMEWORK_SEARCH_PATHS' => '$(inherited) "${YORIN_LLAMA_SLICE}"',
  }
end
