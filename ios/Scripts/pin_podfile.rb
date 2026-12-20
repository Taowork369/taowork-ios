#!/usr/bin/env ruby
# 把 flutter create 生成的标准 Podfile 的 iOS 平台版本固定到 15.0，
# 并强制所有 Pod target 的 IPHONEOS_DEPLOYMENT_TARGET >= 15.0。
# Xcode 27 要求最低部署目标 15.0，否则 Pods.xcodeproj 会触发 Target Integrity 失败。
require 'pathname'

podfile = File.expand_path('../Podfile', __dir__)
unless File.exist?(podfile)
  abort "Podfile not found at #{podfile}"
end

src = File.read(podfile)

# 去掉行首注释并替换 platform :ios, 'x.y' -> '15.0'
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
