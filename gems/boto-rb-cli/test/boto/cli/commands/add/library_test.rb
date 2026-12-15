# frozen_string_literal: true

require "test_helper"
require "support/add_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::AddLibraryTest < Minitest::Test
  include AddCommandHelpers

  def test_library_generates_keep_files_and_helper
    with_solution do |dir|
      add_command(%w[library domain], cwd: dir).call

      assert File.file?(File.join(dir, "libs/domain/src/operations/.keep"))
      assert File.file?(File.join(dir, "libs/domain/src/models/.keep"))
      assert File.file?(File.join(dir, "libs/domain/src/schemas/.keep"))
      refute File.exist?(File.join(dir, "libs/domain/bin"))
      refute File.exist?(File.join(dir, "libs/domain/models"))
      helper = read(dir, "libs/domain/test/test_helper.rb")
      assert_includes helper, %(BOOT.load("domain"))
      refute_includes helper, "rack/mock"
      assert_no_template_leftovers(File.join(dir, "libs", "domain"))
    end
  end

  def test_library_creates_libs_folder_on_add
    with_solution do |dir|
      refute File.directory?(File.join(dir, "libs"))

      add_command(%w[library dominio], cwd: dir).call

      assert File.directory?(File.join(dir, "libs/dominio"))
    end
  end

  def test_library_generates_no_database_config
    with_solution do |dir|
      add_command(%w[library domain], cwd: dir).call

      refute File.exist?(File.join(dir, "libs/domain/config/database.yml"))
    end
  end

  def test_library_project_gemfile_has_no_gems
    with_solution do |dir|
      add_command(%w[library domain], cwd: dir).call

      assert_equal <<~GEMFILE, read(dir, "libs/domain/Gemfile")
        # frozen_string_literal: true

        # Gems this project uses. Run `boto bundle` after changing this file.
        source "https://rubygems.org"
      GEMFILE
    end
  end
end
