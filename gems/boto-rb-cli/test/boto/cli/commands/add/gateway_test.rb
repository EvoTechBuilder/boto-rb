# frozen_string_literal: true

require "test_helper"
require "support/add_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::AddGatewayTest < Minitest::Test
  include AddCommandHelpers

  def test_gateway_generates_the_dockerfile_and_the_production_auth
    with_solution do |dir|
      out = StringIO.new
      assert_equal 0, add_command(%w[gateway borda], cwd: dir, out: out).call

      assert_includes out.string, "create apps/borda/Dockerfile"
      assert_includes read(dir, "apps/borda/config/environments/production/plugins.rb"),
                      "plugin.use :auth, strategy: :basic"
    end
  end

  # :gateway lives in boto-rb-gateway; without the gem in the project's Gemfile the deployed gateway does not boot.
  def test_gateway_project_gemfile_declares_the_template_gem
    with_solution do |dir|
      add_command(%w[gateway borda], cwd: dir).call

      assert_includes read(dir, "apps/borda/Gemfile"), 'gem "boto-rb-gateway"'
    end
  end

  # boto templates install writes the gem in the root Gemfile; declaring it again in the project's breaks bundle.
  def test_gateway_project_gemfile_skips_a_gem_the_root_gemfile_declares
    with_solution do |dir|
      File.write(File.join(dir, "Gemfile"), %(gem "boto-rb-gateway"\n), mode: "a")

      assert_equal 0, add_command(%w[gateway borda], cwd: dir).call

      refute_includes read(dir, "apps/borda/Gemfile"), "boto-rb-gateway"
    end
  end

  def test_official_template_does_not_declare_a_template_gem
    with_solution do |dir|
      add_command(%w[webapi api], cwd: dir).call

      refute_includes read(dir, "apps/api/Gemfile"), 'gem "boto-rb"'
    end
  end
end
