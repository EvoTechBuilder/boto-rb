# frozen_string_literal: true

require "test_helper"
require "support/check_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
# A library is used: an http project that cannot open its credentials fails at boot, before this warning matters.
class Boto::CLI::CheckCredentialsKeyTest < Minitest::Test
  include CheckCommandHelpers

  UNREADABLE_LINE = "domain: config/credentials.yml.enc could not be read with the local key " \
                    "(credentials could not be decrypted: wrong key or corrupted file)"

  def test_credentials_the_local_key_cannot_read_warn_without_failing_the_check
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => EMPTY_GEMFILE })
      sync_projects_gemfile(cwd)
      write_credentials(cwd, Boto::Credentials::KeySource.generate)
      write(cwd, "libs/domain/config/master.key", Boto::Credentials::KeySource.generate)

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_includes out, "No isolation violations"
      assert_equal "#{UNREADABLE_LINE}\n", err
    end
  end

  private

  def write_credentials(cwd, key)
    Boto::Credentials::Store.write(enc_path: File.join(cwd, "libs/domain/config/credentials.yml.enc"),
                                   key: key, yaml_text: "a: 1\n")
  end
end
