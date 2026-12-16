require 'xcodeproj'
proj = Xcodeproj::Project.open('ios/Runner.xcodeproj')
runner = proj.targets.find { |t| t.name == 'Runner' }
w = proj.new_target(:application, 'PorcerunWatch', :watchos, '10.0')
grp = proj.main_group.new_group('PorcerunWatch', 'PorcerunWatch')
srcs = Dir['ios/PorcerunWatch/*.swift'].map { |f| grp.new_file(File.basename(f)) }
w.add_file_references(srcs)
w.resources_build_phase.add_file_reference(grp.new_file('Assets.xcassets'))
w.build_configurations.each do |c|
  s = c.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = 'fr.raphael.runapp.watchkitapp'
  s['PRODUCT_NAME'] = 'PorcerunWatch'
  s['INFOPLIST_FILE'] = 'PorcerunWatch/Info.plist'
  s['GENERATE_INFOPLIST_FILE'] = 'YES'
  s['CODE_SIGN_ENTITLEMENTS'] = 'PorcerunWatch/Watch.entitlements'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['DEVELOPMENT_TEAM'] = ENV['TEAM_ID']
  s['SWIFT_VERSION'] = '5.0'
  s['SDKROOT'] = 'watchos'
  s['SUPPORTED_PLATFORMS'] = 'watchos watchsimulator'
  s['SUPPORTS_MACCATALYST'] = 'NO'
  s.delete('IPHONEOS_DEPLOYMENT_TARGET')
  s['TARGETED_DEVICE_FAMILY'] = '4'
  s['WATCHOS_DEPLOYMENT_TARGET'] = '10.0'
  s['ASSETCATALOG_COMPILER_APPICON_NAME'] = 'AppIcon'
  s['CURRENT_PROJECT_VERSION'] = ENV['BUILD_NUM']
  s['MARKETING_VERSION'] = ENV['APP_VERSION']
  s['SKIP_INSTALL'] = 'YES'
  s['ENABLE_PREVIEWS'] = 'NO'
end
runner.build_configurations.each { |c| c.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements' }
runner.add_dependency(w)
ph = runner.new_copy_files_build_phase('Embed Watch Content')
ph.dst_subfolder_spec = '16'
ph.dst_path = '$(CONTENTS_FOLDER_PATH)/Watch'
bf = ph.add_file_reference(w.product_reference)
bf.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
# placer l'intégration juste après « Frameworks » (avant les scripts Flutter)
runner.build_phases.delete(ph)
i = runner.build_phases.index(runner.frameworks_build_phase) || 0
runner.build_phases.insert(i + 1, ph)
proj.save
puts "Cible montre ajoutée"
