# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class Boto::CLI::Warnings::JobIndexTest < Minitest::Test
  Layout = Struct.new(:src) { def src? = src }
  Project = Struct.new(:name, :path)

  def test_reads_the_src_folder_and_skips_the_tests_of_a_flat_project
    Dir.mktmpdir do |dir|
      write(dir, "src/jobs/ship.rb", "class Orders::Jobs::Ship < Boto::Job\nend\n")
      write(dir, "test/jobs/ship_test.rb", "class Orders::Jobs::ShipTest < Boto::Job\nend\n")

      declared = index(dir, src: true).declarations.map(&:name)
      flat = index(dir, src: false).declarations.map(&:name)

      assert_equal ["Orders::Jobs::Ship"], declared
      assert_equal ["Orders::Jobs::Ship"], flat
    end
  end

  def test_paths_start_at_the_project_folder
    Dir.mktmpdir do |dir|
      write(dir, "src/jobs/ship.rb", "Orders::Jobs::Ship.perform_later\n")

      assert_equal ["apps/orders/src/jobs/ship.rb"], index(dir, src: true, path: "apps/orders").enqueues.map(&:path)
    end
  end

  private

  def index(dir, src:, path: "orders")
    Boto::CLI::Warnings::JobIndex.new(project: Project.new("orders", path), dir: dir, layout: Layout.new(src))
  end

  def write(dir, relative, source)
    path = File.join(dir, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, source)
  end
end
