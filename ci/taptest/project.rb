# 點擊測試的小專案（只有 UI 測試、測已經裝好的 App），不動 App 自己的 Xcode 專案
require 'xcodeproj'
out, sdk = ARGV
project = Xcodeproj::Project.new(File.join(out, 'TapTests.xcodeproj'))
target = project.new_target(:ui_test_bundle, 'TapTests', :ios, sdk)
target.add_file_references([project.new_file(File.expand_path('TapTests.swift', __dir__))])
target.build_configurations.each do |c|
  c.build_settings.merge!('PRODUCT_BUNDLE_IDENTIFIER' => 'tw.studiox.taptests', 'GENERATE_INFOPLIST_FILE' => 'YES', 'SWIFT_VERSION' => '5.0',
                          'CODE_SIGNING_ALLOWED' => 'NO', 'TARGETED_DEVICE_FAMILY' => '1', 'IPHONEOS_DEPLOYMENT_TARGET' => sdk)
end
project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_test_target(target)
scheme.save_as(project.path, 'TapTests')
