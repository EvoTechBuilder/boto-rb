# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "stringio"
require "tmpdir"

# A project without views shares the process with the web projects: the extension leaves it alone.
class Boto::Web::AppExtensionTest < Minitest::Test
  def test_project_without_views_gets_no_route_and_boots_without_the_secret_key
    Dir.mktmpdir do |dir|
      project = Boto::Project.new(name: "plain", template: :webapi, refs: [], line: 1)
      app = Boto::App.new(namespace: Module.new, env_name: "production", env: {}, error_output: StringIO.new,
                          extensions: [Boto::Web::AppExtension.new], extension_options: { web: {} },
                          project_layout: Boto::ProjectLayout.new(project, dir: dir))

      assert_equal 404, Rack::MockRequest.new(app).get("/boto-web/boot.js").status
    end
  end
end
