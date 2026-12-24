# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Generators::FreeFolderTest < Minitest::Test
  Layout = Struct.new(:src) { def src? = src }

  def test_goes_under_src_when_the_project_has_one
    folder = Boto::CLI::Generators::FreeFolder.new(layout: Layout.new(true), name: "jobs")

    assert_equal "src/jobs", folder.path
    assert_equal "test/jobs", folder.test_path
  end

  def test_sits_at_the_root_of_a_flat_project
    folder = Boto::CLI::Generators::FreeFolder.new(layout: Layout.new(false), name: "steps")

    assert_equal "steps", folder.path
    assert_equal "test/steps", folder.test_path
  end
end
