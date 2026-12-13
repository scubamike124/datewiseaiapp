Pod::Spec.new do |s|
  s.name             = 'dw_pcm_player'
  s.version          = '0.1.0'
  s.summary          = 'Plays one sentence of neural-voice speech inside the app audio session.'
  s.description      = 'DateWise: AVAudioPlayer for a WAV buffer, stopped at once on barge-in. Does not own the audio session.'
  s.homepage         = 'https://github.com/scubamike124/datewiseaiapp'
  s.license          = { :type => 'Proprietary' }
  s.author           = { 'DateWise' => 'noreply@datewise.invalid' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform         = :ios, '15.0'
  s.swift_version    = '5.0'
end
