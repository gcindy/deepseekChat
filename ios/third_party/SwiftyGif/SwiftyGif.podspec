Pod::Spec.new do |s|
  s.name             = 'SwiftyGif'
  s.version          = '5.4.3'
  s.summary          = 'High performance Gif engine in Swift.'
  s.homepage         = 'https://github.com/kirualex/SwiftyGif'
  s.license          = { :type => 'MIT', :file => 'LICENSE' }
  s.author           = { 'Alexis Creuzot' => 'alexis.creuzot@gmail.com' }
  s.source           = { :path => '.' }
  s.platform         = :ios, '12.0'
  s.requires_arc     = true
  s.source_files     = 'SwiftyGif/*.{h,swift}'
  s.exclude_files    = 'SwiftyGif/NSImage*.swift'
  s.resource_bundles = { 'SwiftyGif' => ['SwiftyGif/PrivacyInfo.xcprivacy'] }
  s.swift_version    = '5.0'
end
