require 'xcodeproj'

# 把自定义原生文件（NativeBridge / GlassDock / GlassNavigationBar / PrivacyInfo）
# 注册进 flutter create 生成的 Runner target；本脚本不创建任何扩展 target。
project_path = File.expand_path('../Runner.xcodeproj', __dir__)
unless File.exist?(project_path)
  abort "Runner.xcodeproj not found at #{project_path}"
end

project = Xcodeproj::Project.open(project_path)
bundle_id = ENV.fetch('BUNDLE_ID', 'com.taowork.taowork')
app = project.targets.find { |target| target.name == 'Runner' }
abort 'Runner target not found' unless app

deployment_target = ENV.fetch('DEPLOYMENT_TARGET', '15.0')

app.build_configurations.each do |config|
  config.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = bundle_id
  # 免费自签形态：不内嵌任何 entitlement，避免 Xcode 26 索要描述文件。
  config.build_settings.delete('CODE_SIGN_ENTITLEMENTS')
  config.build_settings.delete('DEVELOPMENT_TEAM')
  config.build_settings.delete('PROVISIONING_PROFILE_SPECIFIER')
  config.build_settings['CODE_SIGNING_ALLOWED'] = 'NO'
  config.build_settings['CODE_SIGNING_REQUIRED'] = 'NO'
  config.build_settings['CODE_SIGN_STYLE'] = 'Manual'
  config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = deployment_target
  config.build_settings['CURRENT_PROJECT_VERSION'] = '1'
  config.build_settings['MARKETING_VERSION'] = '2.0.1'
  config.build_settings['SWIFT_VERSION'] = '5.0'
end

runner_group = project.main_group.find_subpath('Runner', true)

privacy_ref = runner_group.children.find { |child| child.name == 'PrivacyInfo.xcprivacy' }
privacy_ref ||= runner_group.new_reference('PrivacyInfo.xcprivacy')
unless app.resources_build_phase.files.any? { |file| file.file_ref == privacy_ref }
  app.resources_build_phase.add_file_reference(privacy_ref)
end

# 把原生能力 Swift 文件加入 Runner 编译源。
app_sources = app.build_phases.find do |phase|
  phase.is_a?(Xcodeproj::Project::Object::PBXSourcesBuildPhase)
end
if app_sources
  ['NativeBridge.swift', 'GlassDock.swift', 'GlassNavigationBar.swift'].each do |file_name|
    ref = runner_group.children.find { |child| child.name == file_name }
    ref ||= runner_group.new_reference(file_name)
    unless app_sources.files.any? { |f| f.file_ref == ref }
      app_sources.add_file_reference(ref)
    end
  end
end

project.save
puts "Configured Runner target #{bundle_id} (deployment #{deployment_target})"
