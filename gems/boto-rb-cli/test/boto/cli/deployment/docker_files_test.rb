# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::DockerFilesTest < Minitest::Test
  def test_ruby_version_comes_from_the_solution_file
    Dir.mktmpdir do |root|
      File.write(File.join(root, ".ruby-version"), "3.4.5\n")

      assert_equal "3.4.5", docker_files(root).locals(project, :sqlite)[:ruby_version]
    end
  end

  def test_ruby_version_falls_back_to_the_running_ruby
    Dir.mktmpdir do |root|
      assert_equal RUBY_VERSION, docker_files(root).locals(project, :sqlite)[:ruby_version]
    end
  end

  def test_locals_carry_the_project_path_and_the_driver_packages
    Dir.mktmpdir do |root|
      locals = docker_files(root).locals(project, :postgres)

      assert_equal "apps/api", locals[:path]
      assert_equal %w[build-essential libssl-dev libpq-dev], locals[:build_packages]
      assert_equal %w[libpq5], locals[:runtime_packages]
    end
  end

  def test_copy_ignore_file_copies_the_template_when_missing
    Dir.mktmpdir do |root|
      assert docker_files(root).copy_ignore_file
      assert_includes File.read(File.join(root, ".dockerignore")), "**/db/*.sqlite3\n"
    end
  end

  def test_copy_ignore_file_keeps_an_existing_one
    Dir.mktmpdir do |root|
      File.write(File.join(root, ".dockerignore"), "mine\n")

      refute docker_files(root).copy_ignore_file
      assert_equal "mine\n", File.read(File.join(root, ".dockerignore"))
    end
  end

  private

  def docker_files(root) = Boto::CLI::Deployment::DockerFiles.new(root: root)

  def project = Boto::Project.new(name: "api", template: :webapi, refs: [], line: 1)
end
