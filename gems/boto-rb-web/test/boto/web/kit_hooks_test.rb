# frozen_string_literal: true

require "test_helper"
require "support/kit_helper"

class Boto::Web::KitHooksTest < Minitest::Test
  include KitHelper

  KitHooks = Boto::Web::KitHooks
  AUTOSIZE = File.join(KitHelper::TESTKIT_ROOT, "src/assets/hooks/autosize.js")

  def test_serves_the_kit_hook_as_javascript
    status, headers, body = hooks.call(env("testkit", "autosize.js"))

    assert_equal 200, status
    assert_equal "text/javascript; charset=utf-8", headers["content-type"]
    assert_equal "nosniff", headers["x-content-type-options"]
    assert_equal File.read(AUTOSIZE), body.join
  end

  def test_an_unknown_kit_or_a_missing_hook_is_not_found
    assert_equal 404, hooks.call(env("nokit", "autosize.js")).first
    assert_equal 404, hooks.call(env("testkit", "missing.js")).first
  end

  def test_a_name_that_leaves_the_kit_folder_is_not_found
    assert_equal 404, hooks.call(env("testkit", "../autosize.js")).first
    assert_equal 404, hooks.call(env("testkit", "autosize.rb")).first
  end

  def test_a_kit_does_not_serve_the_hooks_of_another_kit
    assert_equal 404, hooks.call(env("testkit", "chart.js")).first
  end

  private

  def hooks = KitHooks.new(kits: [testkit_kit])

  def env(kit, name) = { Boto::App::PATH_PARAMS_KEY => { kit:, name: } }
end
