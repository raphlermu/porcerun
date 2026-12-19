require 'xcodeproj'
proj = Xcodeproj::Project.open('ios/Runner.xcodeproj')
runner = proj.targets.find { |t| t.name == 'Runner' }
ext = proj.new_target(:app_extension, 'PorcerunLive', :ios, '16.2')
grp = proj.main_group.new_group('PorcerunLive', 'PorcerunLive')
attr = grp.new_file('LiveAttributes.swift')
wid = grp.new_file('LiveWidget.swift')
grp.new_file('Info.plist')
ext.add_file_references([attr, wid])
runner.add_file_references([attr]) # les mêmes données des deux côtés
ext.build_configurations.each do |c|
  s = c.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = 'fr.raphael.runapp.LiveActivity'
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['INFOPLIST_FILE'] = 'PorcerunLive/Info.plist'
  s['GENERATE_INFOPLIST_FILE'] = 'YES'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['DEVELOPMENT_TEAM'] = ENV['TEAM_ID']
  s['SWIFT_VERSION'] = '5.0'
  s['SDKROOT'] = 'iphoneos'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '16.2'
  s['TARGETED_DEVICE_FAMILY'] = '1'
  s['SKIP_INSTALL'] = 'YES'
  s['ENABLE_PREVIEWS'] = 'NO'
  s['CURRENT_PROJECT_VERSION'] = ENV['BUILD_NUM']
  s['MARKETING_VERSION'] = ENV['APP_VERSION']
  s['LD_RUNPATH_SEARCH_PATHS'] = '$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks'
end
runner.add_dependency(ext)
ph = runner.new_copy_files_build_phase('Embed Foundation Extensions')
ph.dst_subfolder_spec = '13'
bf = ph.add_file_reference(ext.product_reference)
bf.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
# avant les scripts Flutter (évite un cycle de dépendances)
runner.build_phases.delete(ph)
i = runner.build_phases.index(runner.frameworks_build_phase) || 0
runner.build_phases.insert(i + 1, ph)
proj.save
puts "Extension Sortie en direct ajoutée"
