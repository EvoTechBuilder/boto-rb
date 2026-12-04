# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::CompanionTest < Minitest::Test
  APP = ->(_env) { [200, {}, []] }

  def setup
    Boto::CLI::Companion.reset!
  end

  def teardown
    Boto::CLI::Companion.reset!
  end

  def test_define_registers_the_port_and_the_app_block
    define_management_ui

    definition = Boto::CLI::Companion.all.find { _1.name == :management_ui }

    assert_equal "BOTO_MANAGEMENT_PORT", definition.env
    assert_equal 3900, definition.default
    assert_same APP, definition.app_block.call(:context)
  end

  def test_all_loads_the_companion_files_of_the_gems
    Dir.mktmpdir do |dir|
      write_companion_file(dir)
      $LOAD_PATH.unshift(dir)
      Boto::CLI::Companion.gem_files = nil
      begin
        assert_includes Boto::CLI::Companion.all.map(&:name), :gem_companion
      ensure
        $LOAD_PATH.delete(dir)
        Boto::CLI::Companion.gem_files = []
      end
    end
  end

  def test_reset_forgets_the_registered_companions
    define_management_ui
    Boto::CLI::Companion.reset!

    refute_includes Boto::CLI::Companion.all.map(&:name), :management_ui
  end

  def test_name_must_be_a_symbol
    error = assert_raises(ArgumentError) { Boto::CLI::Companion.define("management_ui") { |_c| nil } }

    assert_match(/Symbol/, error.message)
  end

  def test_define_needs_a_block
    assert_raises(ArgumentError) { Boto::CLI::Companion.define(:management_ui) }
  end

  def test_port_is_required
    error = assert_raises(ArgumentError) do
      Boto::CLI::Companion.define(:management_ui) { |companion| companion.app { APP } }
    end

    assert_match(/port\(env:, default:\)/, error.message)
  end

  def test_app_is_required
    error = assert_raises(ArgumentError) do
      Boto::CLI::Companion.define(:management_ui) { |companion| companion.port env: "X", default: 3900 }
    end

    assert_match(/needs app/, error.message)
  end

  def test_default_port_must_be_an_integer
    error = assert_raises(ArgumentError) do
      Boto::CLI::Companion.define(:management_ui) do |companion|
        companion.port env: "X", default: "3900"
        companion.app { APP }
      end
    end

    assert_match(/Integer/, error.message)
  end

  def test_a_name_cannot_be_defined_twice
    define_management_ui

    assert_raises(ArgumentError) { define_management_ui }
  end

  private

  def define_management_ui
    Boto::CLI::Companion.define(:management_ui) do |companion|
      companion.port env: "BOTO_MANAGEMENT_PORT", default: 3900
      companion.app { |_context| APP }
    end
  end

  def write_companion_file(dir)
    path = File.join(dir, "boto", "companions")
    FileUtils.mkdir_p(path)
    File.write(File.join(path, "gem_companion.rb"), <<~RUBY)
      Boto::CLI::Companion.define(:gem_companion) do |companion|
        companion.port env: "GEM_COMPANION_PORT", default: 3950
        companion.app { |_context| ->(_env) { [200, {}, []] } }
      end
    RUBY
  end
end
