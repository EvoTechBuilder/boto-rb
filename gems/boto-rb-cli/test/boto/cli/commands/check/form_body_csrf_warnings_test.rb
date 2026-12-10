# frozen_string_literal: true

require "test_helper"
require "support/check_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::CheckFormBodyCsrfWarningsTest < Minitest::Test
  include CheckCommandHelpers

  MESSAGE = format(Boto::CLI::Warnings::FormBodyCsrf::MESSAGE, project: "orders", endpoint: "Orders::Form")

  SESSIONS_PLUGINS = <<~RUBY
    Boto::Plugin.configure do |plugin|
      plugin.use :sessions
    end
  RUBY

  SESSIONS_AND_CSRF_PLUGINS = <<~RUBY
    Boto::Plugin.configure do |plugin|
      plugin.use :sessions
      plugin.use :csrf
    end
  RUBY

  FORM_INPUT_SCHEMA = <<~RUBY
    class Orders::FormInput < Boto::Schema
      field :name, String
    end
  RUBY

  FORM_ENDPOINT = <<~RUBY
    class Orders::Form < Boto::Endpoint
      post "/forms"
      body Orders::FormInput, form: true

      def call(**) = {}
    end
  RUBY

  def test_form_body_with_sessions_and_no_csrf_is_pointed_out
    Dir.mktmpdir do |cwd|
      write_form_orders(cwd, SESSIONS_PLUGINS)

      _status, _out, err = check_result(cwd)

      assert_includes err, MESSAGE
    end
  end

  def test_form_body_with_sessions_and_csrf_does_not_warn
    Dir.mktmpdir do |cwd|
      write_form_orders(cwd, SESSIONS_AND_CSRF_PLUGINS)

      _status, _out, err = check_result(cwd)

      refute_includes err, MESSAGE
    end
  end

  private

  def write_form_orders(cwd, plugins)
    write_solution(cwd)
    write_gemfiles(cwd, { "apps/orders" => SECURITY_GEMFILE })
    write(cwd, "apps/orders/config/plugins.rb", plugins)
    write(cwd, "apps/orders/src/schemas/form_input.rb", FORM_INPUT_SCHEMA)
    write(cwd, "apps/orders/src/endpoints/form.rb", FORM_ENDPOINT)
    sync_projects_gemfile(cwd)
  end
end
