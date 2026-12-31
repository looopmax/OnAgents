# Isolated simulator UI tests for native alerts and iPadOS window gestures.
require 'xcodeproj'
project = Xcodeproj::Project.new("Window.xcodeproj")
target = project.new_target(:ui_test_bundle, 'Window', :ios, '16.0')
source = project.main_group.new_file('ios_window.swift')
target.add_file_references([source])
target.build_configurations.each do |config|
  settings = config.build_settings
  settings['SWIFT_VERSION'] = '5.0'
  settings['GENERATE_INFOPLIST_FILE'] = 'YES'
  settings['PRODUCT_BUNDLE_IDENTIFIER'] = 'dev.looopmax.onagents.windowtests'
  settings['TARGETED_DEVICE_FAMILY'] = '1,2'
  settings['SUPPORTED_PLATFORMS'] = 'iphonesimulator'
  settings['SDKROOT'] = 'iphonesimulator'
  settings['TEST_TARGET_NAME'] = ''
end
project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(target,false)
scheme.add_test_target(target)
scheme.save_as(project.path, 'Window', true)
