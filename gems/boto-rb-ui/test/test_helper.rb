# frozen_string_literal: true

# Loads the repository bundle, so a plain `rake test` never picks an installed boto-rb gem.
require "bundler/setup"
require "minitest/autorun"
require "boto/web"

# The kit loads from this checkout, as Boto loads it from the bundle in a project.
Boto::Web::UI.load(find_files: ->(_pattern) { [File.expand_path("../lib/boto/ui/core/ui.rb", __dir__)] })
