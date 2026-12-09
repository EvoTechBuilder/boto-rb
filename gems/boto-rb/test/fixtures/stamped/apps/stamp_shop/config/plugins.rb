# frozen_string_literal: true

Boto::Plugin.configure do |plugin|
  plugin.use BootTestPlugins::Stamp
end
