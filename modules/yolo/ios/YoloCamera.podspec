Pod::Spec.new do |s|
  s.name = 'YoloCamera'
  s.version = '1.0.0'
  s.summary = 'On-device YOLO camera for Basketball Camera'
  s.author = 'Basketball Camera'
  s.homepage = 'https://docs.ultralytics.com/'
  s.license = 'AGPL-3.0'
  s.source = { :path => '.' }
  s.platform = :ios, '16.4'
  s.swift_version = '5.9'
  s.static_framework = true
  s.dependency 'ExpoModulesCore'
  s.source_files = '*.swift'
  s.resources = 'YoloModels.bundle'
  s.frameworks = 'AVFoundation', 'CoreML', 'Vision'
end
