# frozen_string_literal: true

Boto::Plugin.configure do |plugin|
  plugin.use Boto::BootLifecycleTest::Recorder, label: "lc_shop", probe: "LcShop::Ping"
end
