# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"

# Runs in a fresh process: the test process already has the core loaded by other tests.
class LoaderTest < Minitest::Test
  GEM_ROOT = File.expand_path("../../..", __dir__)

  def test_require_loads_the_version_without_the_core
    code = 'require "boto/orm"; puts Boto::Orm::VERSION; p defined?(Boto::Endpoint)'

    output, status = Open3.capture2e(RbConfig.ruby, "-rbundler/setup", "-Ilib", "-e", code, chdir: GEM_ROOT)

    assert_predicate status, :success?, output
    assert_equal "2.6.0\nnil\n", output
  end
end
