# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::SecretKeyFileTest < Minitest::Test
  FILE = Boto::CLI::Server::SecretKeyFile::FILE
  KEY = "BOTO_SECRET_KEY"
  GENERATED = "generated"

  def setup
    @dir = Dir.mktmpdir
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def test_appends_a_key_to_a_project_without_one
    written = key_file.write([@dir])

    assert_equal [File.join(@dir, FILE)], written
    assert_equal "#{KEY}=#{GENERATED}\n", File.read(File.join(@dir, FILE))
  end

  def test_keeps_a_key_already_written_so_the_next_run_reuses_it
    key_file.write([@dir])

    assert_empty key_file.write([@dir])
    assert_equal "#{KEY}=#{GENERATED}\n", File.read(File.join(@dir, FILE))
  end

  def test_a_key_in_the_environment_writes_nothing
    file = key_file(process_env: { KEY => "from-env" })

    assert_empty file.write([@dir])
    refute_path_exists File.join(@dir, FILE)
  end

  def test_a_key_in_the_project_env_files_writes_nothing
    File.write(File.join(@dir, ".env"), "#{KEY}=from-file\n")

    assert_empty key_file.write([@dir])
  end

  def test_only_appends_and_keeps_the_rest_of_the_file
    path = File.join(@dir, FILE)
    File.write(path, "PORT=3001")

    key_file.write([@dir])

    assert_equal "PORT=3001\n#{KEY}=#{GENERATED}\n", File.read(path)
  end

  def test_write_projects_gives_a_key_only_to_web_projects
    project = Struct.new(:template, :path)
    projects = [project.new(:web, "apps/painel"), project.new(:webapi, "apps/pedidos")]
    FileUtils.mkdir_p(File.join(@dir, "apps/painel"))
    FileUtils.mkdir_p(File.join(@dir, "apps/pedidos"))

    written = key_file.write_projects(projects, root: @dir)

    assert_equal [File.join(@dir, "apps/painel", FILE)], written
    refute_path_exists File.join(@dir, "apps/pedidos", FILE)
  end

  private

  def key_file(process_env: {})
    Boto::CLI::Server::SecretKeyFile.new(env_name: "development", process_env:, generate: -> { GENERATED })
  end
end
