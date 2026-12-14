require 'xcodeproj'

repo, crypto, framework, stage, entitlements = ARGV
project = Xcodeproj::Project.new('Harness.xcodeproj')
target = project.new_target(:application, 'Harness', :ios, '15.0')
sources = [File.join(repo, 'verification', 'Harness.m'),
           File.join(crypto, 'CryptoManager.m'), File.join(crypto, 'mkcert.c')]
input = File.expand_path('../Input', crypto)
sources << File.join(input, 'KeyboardInputField.m') unless stage == 'old'
sources.each { |path| target.add_file_references([project.main_group.new_file(path)]) }
binary = project.frameworks_group.new_file(framework)
target.frameworks_build_phase.add_file_reference(binary)
embed = target.new_copy_files_build_phase('Embed OpenSSL')
embed.dst_subfolder_spec = '10'
embed.add_file_reference(binary).settings = {'ATTRIBUTES' => ['CodeSignOnCopy', 'RemoveHeadersOnCopy']}
target.build_configurations.each do |config|
  config.build_settings.merge!({
    'CLANG_ENABLE_OBJC_ARC' => 'YES', 'CLANG_ENABLE_MODULES' => 'YES',
    'PRODUCT_BUNDLE_IDENTIFIER' => 'dev.matchall.pairingverify',
    'PRODUCT_NAME' => 'Harness', 'GENERATE_INFOPLIST_FILE' => 'YES',
    'MARKETING_VERSION' => '1.0', 'CURRENT_PROJECT_VERSION' => stage == 'old' ? '1' : '2',
    'TARGETED_DEVICE_FAMILY' => '2', 'DEVELOPMENT_TEAM' => 'MATCHTEST1',
    'CODE_SIGN_ENTITLEMENTS' => entitlements, 'CODE_SIGN_IDENTITY' => '-',
    'HEADER_SEARCH_PATHS' => [crypto, input, File.expand_path('../Utility', crypto)],
    'FRAMEWORK_SEARCH_PATHS' => ['$(inherited)', File.dirname(framework)],
    'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/Frameworks'],
    'GCC_PREFIX_HEADER' => File.expand_path('../prefix.h', Dir.pwd),
    'GCC_PREPROCESSOR_DEFINITIONS' => stage == 'old' ? ['$(inherited)', 'SEED=1'] : ['$(inherited)']
  })
end
project.save
