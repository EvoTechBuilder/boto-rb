# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::DispatchTest < Minitest::Test
  Dispatch = Boto::CLI::Dispatch
  ARGV_SAMPLE = %w[bundle --local].freeze

  def setup
    @root = Dir.mktmpdir
    File.write(File.join(@root, "Botofile"), "")
    @bin = File.join(@root, "bin", "boto")
    FileUtils.mkdir_p(File.dirname(@bin))
    File.write(@bin, "#!/bin/sh\n")
    File.chmod(0o755, @bin)
    @folder = File.join(@root, "apps", "shop")
    FileUtils.mkdir_p(@folder)
    @calls = []
    @env = {}
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_hands_the_run_to_the_solution_bin_from_a_subfolder
    dispatch.call(dir: @folder, argv: ARGV_SAMPLE)

    assert_equal [[@bin, *ARGV_SAMPLE]], @calls
    assert_equal "1", @env[Dispatch::VARIABLE]
  end

  def test_does_not_hand_over_again_when_already_dispatched
    @env[Dispatch::VARIABLE] = "1"

    assert_nil dispatch.call(dir: @folder, argv: ARGV_SAMPLE)
    assert_empty @calls
  end

  def test_does_not_hand_over_without_a_bin_boto
    FileUtils.rm(@bin)

    assert_nil dispatch.call(dir: @folder, argv: ARGV_SAMPLE)
    assert_empty @calls
    refute @env.key?(Dispatch::VARIABLE)
  end

  def test_does_not_hand_over_to_a_bin_boto_that_is_not_executable
    File.chmod(0o644, @bin)

    assert_nil dispatch.call(dir: @folder, argv: ARGV_SAMPLE)
    assert_empty @calls
  end

  def test_does_nothing_outside_a_solution
    Dir.mktmpdir do |outside|
      assert_nil dispatch.call(dir: outside, argv: ARGV_SAMPLE)
    end

    assert_empty @calls
  end

  private

  def dispatch
    Dispatch.new(env: @env, exec: ->(*command) { @calls << command })
  end
end
