# frozen_string_literal: true

require "test_helper"

# Zeitwerk raises when a file's name does not match the constant it defines, so eager loading catches that.
class Boto::CLI::EagerLoadTest < Minitest::Test
  def test_eager_load_all_accepts_every_file
    Zeitwerk::Loader.eager_load_all

    assert_kind_of Module, Boto::CLI::Runner
  end
end
