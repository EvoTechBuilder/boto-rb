# frozen_string_literal: true

Boto::Plugin.configure do |plugin|
  plugin.use Boto::BootLifecycleTest::Recorder, label: "lc_broken", probe: "LcBroken::Ping"
  plugin.use Boto::BootLifecycleTest::FailingStart
end
