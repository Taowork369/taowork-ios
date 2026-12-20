#!/usr/bin/env ruby
# 保证 ios/Podfile 存在且 platform 固定到 iOS 15.0，并强制所有 Pod target
# 的 IPHONEOS_DEPLOYMENT_TARGET >= 15.0。
# 背景：CI 用 `flutter create --no-pub` 重建标准 ios 目录，某些 Flutter 版本
# 不生成 Podfile；Xcode 27 要求最低部署目标 15.0，否则 Pods.xcodeproj
# 触发 Target Integrity 失败。
require 'pathname'

podfile = File.expand_path('../Podfile', __dir__)

unless File.exist?(podfile)
  File.write(podfile, <<~PODFILE)
    platform :ios, '15.0'

    def flutter_root
      generated_xcode_build_settings_path = File.expand_path(File.join('..', 'Flutter', 'Generated.xcconfig'), __FILE__)
      unless File.exist?(generated_xcode_build_settings_path)
        raise "\#{generated_xcode_build_settings_path} not found. Run 'flutter pub get' first."
      end
      File.foreach(generated_xcode_build_settings_path) do |line|
        matches = line.match(/FLUTTER_ROOT\\=(.*)/)
        return matches[1].strip if matches
      end
      raise 'FLUTTER_ROOT not found in Generated.xcconfig'
    end

    require File.expand_path(File.join('packages', 'flutter_tools', 'bin', 'podhelper'), flutter_root)

    flutter_ios_podfile_setup

    target 'Runner' do
      use_frameworks!
      use_modular_headers!
      flutter_install_all_ios_pods File.dirname(File.realpath(__FILE__))
    end

    post_install do |installer|
      installer.pods_project.targets.each do |target|
        flutter_additional_ios_build_settings(target)
        target.build_configurations.each do |config|
          config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
        end
      end
    end
  PODFILE
  puts "Podfile created at #{podfile}"
else
  src = File.read(podfile)
  src = src.sub(/^#?\s*platform :ios, '[\d.]+'/, "platform :ios, '15.0'")
  unless src.include?('post_install')
    src << "\n"
    src << "post_install do |installer|\n"
    src << "  installer.pods_project.targets.each do |target|\n"
    src << "    target.build_configurations.each do |config|\n"
    src << "      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'\n"
    src << "    end\n"
    src << "  end\n"
    src << "end\n"
  end
  File.write(podfile, src)
  puts "Podfile pinned to iOS 15.0 (#{podfile})"
end
