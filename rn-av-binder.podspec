require 'json'
package = JSON.parse(File.read(File.join(__dir__, 'package.json')))

Pod::Spec.new do |s|
  s.name           = 'rn-av-binder'
  s.version        = package['version']
  s.summary        = package['description']
  s.license        = { :type => 'MIT' }
  s.homepage       = 'https://github.com/yourname/rn-av-binder'
  s.authors        = { 'Author' => 'mustneerahmadr7@gmail.com' }
  s.source         = { :git => 'https://github.com/yourname/rn-av-binder.git',
                       :tag => s.version.to_s }
  s.platforms      = { :ios => '15.0' }
  s.swift_version  = '5.9'
  s.source_files   = 'ios/**/*.swift'
  s.dependency     'ExpoModulesCore'
end
