# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "rbconfig"
require "shellwords"
require "stringio"
require "tmpdir"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::CredentialsCommandTest < Minitest::Test
  SOLUTION_NAME = "loja"
  PROJECT = "pedidos"
  KEY_ENV = "BOTO_MASTER_KEY"
  EDITOR_ENV = { "EDITOR" => "fake-editor" }.freeze
  KEY_FILE_MODE = 0o600
  VALID_YAML = "aws:\n  access_key_id: abc\n"
  NOT_RUN = ->(*) { raise "the editor must not run" }

  def setup
    @root = Dir.mktmpdir
    @dir = create_solution(@root)
    @out = StringIO.new
    @err = StringIO.new
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_first_edit_creates_the_key_with_owner_only_mode_and_the_file
    status = edit(VALID_YAML)

    assert_equal 0, status
    assert_equal KEY_FILE_MODE, File.stat(key_path).mode & 0o777
    assert File.file?(enc_path)
    assert_includes @out.string, "Created pedidos/config/master.key. Keep it out of git"
    assert_includes @out.string, "Saved pedidos/config/credentials.yml.enc"
  end

  def test_show_prints_what_the_editor_wrote
    edit(VALID_YAML)
    @out = StringIO.new

    assert_equal 0, run_command(["show", PROJECT])
    assert_equal VALID_YAML, @out.string
  end

  def test_second_edit_gives_the_editor_the_previous_text_with_comments
    edit("# keep me\naws:\n  access_key_id: abc\n")
    seen = nil

    status = run_command(["edit", PROJECT], env: EDITOR_ENV,
                                            runner: lambda { |*command|
                                              seen = File.read(command.last)
                                              true
                                            })

    assert_equal "# keep me\naws:\n  access_key_id: abc\n", seen
    assert_equal 0, status
    assert_includes @out.string, "No changes"
  end

  def test_invalid_yaml_is_not_saved_and_keeps_the_previous_file
    edit(VALID_YAML)
    before = File.binread(enc_path)

    status = edit("a: [")

    assert_equal 1, status
    assert_equal before, File.binread(enc_path)
    assert_includes @err.string, "Not saved: fix the YAML and run boto credentials edit again"
  end

  def test_invalid_yaml_reopens_the_same_file_and_a_retry_is_saved
    edit(VALID_YAML)
    answers = ["a: [", "aws:\n  token: t\n"]
    seen = []
    runner = lambda do |*command|
      seen << [command.last, File.read(command.last)]
      File.write(command.last, answers.shift)
      true
    end

    status = run_command(["edit", PROJECT], env: EDITOR_ENV, runner: runner, input: TtyInput.new("\n"))

    assert_equal 0, status
    key = File.read(key_path).strip
    assert_equal "aws:\n  token: t\n", ::Boto::Credentials::Cipher.decrypt(File.read(enc_path), key)
    assert_equal seen.first.first, seen.last.first
    assert_equal "a: [", seen.last.last
    assert_includes @err.string, "Edit again? [Y/n] "
    refute_path_exists File.dirname(seen.first.first)
  end

  def test_declining_the_retry_saves_nothing
    edit(VALID_YAML)
    before = File.binread(enc_path)
    calls = 0
    runner = lambda { |*command|
      calls += 1
      File.write(command.last, "a: [")
      true
    }

    status = run_command(["edit", PROJECT], env: EDITOR_ENV, runner: runner, input: TtyInput.new("n\n"))

    assert_equal 1, status
    assert_equal 1, calls
    assert_equal before, File.binread(enc_path)
    assert_match(%r{Edit again\? \[Y/n\] Not saved\n\z}, @err.string)
  end

  def test_without_a_terminal_invalid_yaml_is_not_asked_again
    calls = 0
    runner = lambda { |*command|
      calls += 1
      File.write(command.last, "a: [")
      true
    }

    status = run_command(["edit", PROJECT], env: EDITOR_ENV, runner: runner, input: StringIO.new("\n"))

    assert_equal 1, status
    assert_equal 1, calls
    refute_includes @err.string, "Edit again?"
    assert_includes @err.string, "Not saved: fix the YAML and run boto credentials edit again"
  end

  def test_missing_editor_raises_with_the_hint
    error = assert_raises(Boto::CLI::Error) { run_command(["edit", PROJECT], env: {}, runner: NOT_RUN) }

    assert_includes error.message, %(EDITOR="code --wait" boto credentials edit)
  end

  def test_boto_master_key_in_env_is_used_and_no_key_file_is_created
    key = ::Boto::Credentials::KeySource.generate

    edit("aws:\n  token: t\n", env: EDITOR_ENV.merge(KEY_ENV => key))

    refute_path_exists key_path
    assert_equal "aws:\n  token: t\n", ::Boto::Credentials::Cipher.decrypt(File.read(enc_path), key)
  end

  def test_show_without_the_encrypted_file_raises
    error = assert_raises(Boto::CLI::Error) { run_command(["show", PROJECT], env: {}, runner: NOT_RUN) }

    assert_equal "pedidos has no config/credentials.yml.enc (run boto credentials edit pedidos)", error.message
  end

  def test_show_without_any_key_raises
    edit(VALID_YAML)
    FileUtils.rm(key_path)

    error = assert_raises(Boto::CLI::Error) { run_command(["show", PROJECT], env: {}, runner: NOT_RUN) }

    assert_equal "pedidos: config/credentials.yml.enc needs BOTO_MASTER_KEY or config/master.key", error.message
  end

  def test_show_with_the_wrong_key_raises_invalid_key
    edit(VALID_YAML)

    assert_raises(::Boto::Credentials::InvalidKey) do
      run_command(["show", PROJECT], env: { KEY_ENV => "0" * 64 }, runner: NOT_RUN)
    end
  end

  def test_boto_project_is_the_default_project
    edit(VALID_YAML)
    @out = StringIO.new

    run_command(["show"], env: { "BOTO_PROJECT" => PROJECT }, runner: NOT_RUN)

    assert_equal VALID_YAML, @out.string
  end

  def test_temporary_file_is_owner_only_and_its_directory_is_removed
    seen = nil
    runner = lambda do |*command|
      seen = command.last
      @file_mode = File.stat(seen).mode & 0o777
      File.write(seen, VALID_YAML)
      true
    end

    edit(VALID_YAML, runner: runner)

    assert_equal KEY_FILE_MODE, @file_mode
    refute_path_exists seen
    refute_path_exists File.dirname(seen)
  end

  def test_editor_failure_saves_nothing_and_removes_the_temporary_file
    seen = nil

    error = assert_raises(Boto::CLI::Error) do
      run_command(["edit", PROJECT], env: EDITOR_ENV, runner: lambda { |*command|
        seen = command.last
        false
      })
    end

    assert_equal "the editor did not finish successfully, nothing was saved", error.message
    refute_path_exists enc_path
    refute_path_exists File.dirname(seen)
  end

  def test_real_editor_receives_the_file_path
    script = File.join(@root, "fake_editor.rb")
    File.write(script, "File.write(ARGV.fetch(0), #{VALID_YAML.dump})\n")
    editor = "#{RbConfig.ruby} #{Shellwords.escape(script)}"

    status = run_command(["edit", PROJECT], env: { "EDITOR" => editor },
                                            runner: Boto::CLI::Commands::Credentials::DEFAULT_RUNNER)

    assert_equal 0, status
    assert_equal VALID_YAML, ::Boto::Credentials::Cipher.decrypt(File.read(enc_path), File.read(key_path).strip)
  end

  def test_missing_subcommand_or_project_name_prints_usage
    error = assert_raises(Boto::CLI::Error) { run_command(["rotate", PROJECT], runner: NOT_RUN) }
    assert_equal "Usage: boto credentials <edit|show> [project]", error.message

    error = assert_raises(Boto::CLI::Error) { run_command(["show"], env: {}, runner: NOT_RUN) }
    assert_equal "Usage: boto credentials <edit|show> [project]", error.message
  end

  private

  def key_path = File.join(@dir, "apps", PROJECT, "config", "master.key")

  def enc_path = File.join(@dir, "apps", PROJECT, "config", "credentials.yml.enc")

  # Edits with an editor that replaces the whole text with the given one.
  def edit(text, env: EDITOR_ENV, runner: writer(text))
    run_command(["edit", PROJECT], env: env, runner: runner)
  end

  def writer(text) = ->(*command) { File.write(command.last, text) && true }

  # A stand-in for a terminal: a StringIO that claims to be a tty.
  class TtyInput < StringIO
    def tty? = true
  end

  def run_command(argv, env: {}, runner: NOT_RUN, input: StringIO.new)
    Boto::CLI::Commands::Credentials.new(argv, out: @out, err: @err, cwd: @dir, env: env,
                                               process_runner: runner, input: input).call
  end

  def create_solution(root)
    quiet = { out: StringIO.new, err: StringIO.new }
    Boto::CLI::Commands::New.new([SOLUTION_NAME], cwd: root, **quiet).call
    dir = File.join(root, SOLUTION_NAME)
    Boto::CLI::Commands::Add.new(["webapi", PROJECT], cwd: dir, **quiet).call
    dir
  end
end
