# frozen_string_literal: true

require "boto"
require "boto/web"
require_relative "schemas/cart_schema"
require_relative "endpoints/cart"
require_relative "components/counter"
require_relative "views/cart"

# The app of the layout benchmark: the cart page of web/, with a layout that renders a component on every page.
# The secret is a constant of the benchmark: the snapshots need one, and nothing here is a real credential.
module BenchWebLayout
  DIR = __dir__
  SECRET = "bench-web-secret-key-0123456789abcdef-not-a-credential"
  PROJECT = Boto::Project.new(name: "bench_web_layout", template: :webapi, refs: [], line: 1)
  LAYOUT = Boto::ProjectLayout.new(PROJECT, dir: DIR)

  APP = Boto::App.new(namespace: self, env_name: "production", env: { "BOTO_SECRET_KEY" => SECRET },
                      error_output: $stderr, extensions: [Boto::Web::AppExtension.new],
                      extension_options: { web: {} }, project_layout: LAYOUT)
end
