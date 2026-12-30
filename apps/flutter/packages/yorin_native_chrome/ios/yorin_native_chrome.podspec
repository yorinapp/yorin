#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint yorin_native_chrome.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'yorin_native_chrome'
  s.version          = '0.0.1'
  s.summary          = 'Native iPhone chrome (UIKit tab bar) for the Yorin Flutter app.'
  s.description      = <<-DESC
Native iPhone chrome (UIKit tab bar) for the Yorin Flutter app.
                       DESC
  s.homepage         = 'https://yorin.app'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Yorin' => 'yorinapp@users.noreply.github.com' }
  s.source           = { :path => '.' }
  s.source_files = 'yorin_native_chrome/Sources/yorin_native_chrome/**/*'
  s.dependency 'Flutter'
  s.platform = :ios, '17.0'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'

  # If your plugin requires a privacy manifest, for example if it uses any
  # required reason APIs, update the PrivacyInfo.xcprivacy file to describe your
  # plugin's privacy impact, and then uncomment this line. For more information,
  # see https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
  # s.resource_bundles = {'yorin_native_chrome_privacy' => ['yorin_native_chrome/Sources/yorin_native_chrome/PrivacyInfo.xcprivacy']}
end
