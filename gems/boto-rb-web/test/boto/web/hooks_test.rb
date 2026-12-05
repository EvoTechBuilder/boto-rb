# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/app_layout"

class Boto::Web::HooksTest < Minitest::Test
  Hooks = Boto::Web::Hooks
  HOOKS_DIR = File.join(WebAppLayout::DIR, "assets/hooks")

  def test_serves_the_hook_as_javascript
    status, headers, body = Hooks.new(directory: HOOKS_DIR).call(env("chart.js"))

    assert_equal 200, status
    assert_equal "text/javascript; charset=utf-8", headers["content-type"]
    assert_equal File.read(File.join(HOOKS_DIR, "chart.js")), body.join
  end

  def test_a_missing_hook_is_not_found
    assert_equal 404, Hooks.new(directory: HOOKS_DIR).call(env("missing.js")).first
  end

  def test_a_name_that_leaves_the_folder_is_not_found
    hooks = Hooks.new(directory: HOOKS_DIR)

    assert_equal 404, hooks.call(env("../../counter.js")).first
    assert_equal 404, hooks.call(env("chart.rb")).first
  end

  def test_production_reads_each_hook_once
    Dir.mktmpdir do |dir|
      path = File.join(dir, "map.js")
      File.write(path, "one")
      hooks = Hooks.new(directory: dir)
      hooks.call(env("map.js"))
      File.write(path, "two")

      assert_equal "one", hooks.call(env("map.js")).last.join
    end
  end

  def test_development_reads_the_hook_on_each_request
    Dir.mktmpdir do |dir|
      path = File.join(dir, "map.js")
      File.write(path, "one")
      hooks = Hooks.new(directory: dir, reload: true)
      hooks.call(env("map.js"))
      File.write(path, "two")

      assert_equal "two", hooks.call(env("map.js")).last.join
    end
  end

  private

  def env(name) = { Boto::App::PATH_PARAMS_KEY => { name: } }
end
