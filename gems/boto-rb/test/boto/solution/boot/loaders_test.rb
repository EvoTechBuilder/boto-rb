# frozen_string_literal: true

require "test_helper"
require "stringio"

module BootLoadersTestDoubles
  class FailingLoader
    def unload = raise("boom")
  end

  class QuietLoader
    attr_reader :unloads

    def initialize = @unloads = 0

    def unload = @unloads += 1
  end
end

class BootLoadersTest < Minitest::Test
  def setup
    @output = StringIO.new
    @registry = {}
    @loaders = Boto::Boot::Loaders.new(solution: nil, root: "/unused",
                                       warnings: Boto::Boot::Warnings.new(@output), registry: @registry)
  end

  def test_discard_unloads_only_the_named_loaders
    quiet = BootLoadersTestDoubles::QuietLoader.new
    @registry.merge!("api" => quiet, "orders" => BootLoadersTestDoubles::QuietLoader.new)

    @loaders.discard(["api"])

    assert_equal 1, quiet.unloads
    assert_equal ["orders"], @registry.keys
  end

  def test_unload_all_warns_about_a_failure_and_still_clears_the_registry
    @registry.merge!("api" => BootLoadersTestDoubles::FailingLoader.new)

    @loaders.unload_all

    assert_equal "Boto: failed to unload project api (RuntimeError): boom\n", @output.string
    assert_empty @registry
  end
end
