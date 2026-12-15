# frozen_string_literal: true

require "test_helper"
require "support/check_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::CheckEndpointCookiesWarningsTest < Minitest::Test
  include CheckCommandHelpers

  LOGOUT_PATH = "apps/orders/src/endpoints/logout.rb"

  CSRF_MESSAGE = format(Boto::CLI::Warnings::EndpointCookieCsrf::MESSAGE, project: "orders",
                                                                          file: "src/endpoints/logout.rb", line: 2, verb: "POST", names: ":session")

  LOGOUT = <<~RUBY
    class Orders::Logout < Boto::Endpoint
      post "/logout"
      cookie :session
      def call = {}
    end
  RUBY

  LOGIN = <<~RUBY
    class Orders::Login < Boto::Endpoint
      post "/login"
      sets_cookie :session, same_site: :strict
      def call = {}
    end
  RUBY

  UNDECLARED = <<~RUBY
    class Orders::Logout < Boto::Endpoint
      get "/logout"
      def call = get_cookie(:session)
    end
  RUBY

  GET_WITH_COOKIE = <<~RUBY
    class Orders::Logout < Boto::Endpoint
      get "/logout"
      cookie :session
      def call = {}
    end
  RUBY

  def test_post_reading_a_cookie_without_csrf_or_strict_warns_without_failing
    Dir.mktmpdir do |cwd|
      write_logout(cwd, LOGOUT)

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 3 projects\n", out
      assert_equal "#{CSRF_MESSAGE}\n", err
    end
  end

  def test_strict_same_site_on_the_cookie_in_another_endpoint_does_not_warn
    Dir.mktmpdir do |cwd|
      write_logout(cwd, LOGOUT)
      write(cwd, "apps/orders/src/endpoints/login.rb", LOGIN)

      _status, _out, err = check_result(cwd)

      refute_includes err, "changes state with POST"
    end
  end

  def test_undeclared_cookie_is_pointed_out_with_its_file_and_line
    Dir.mktmpdir do |cwd|
      write_logout(cwd, UNDECLARED)

      _status, _out, err = check_result(cwd)

      assert_equal "orders: src/endpoints/logout.rb:3 uses the cookie :session, which the endpoint does not declare " \
                   "(add `cookie :session` to the class)\n", err
    end
  end

  def test_declared_cookie_on_a_get_does_not_warn
    Dir.mktmpdir do |cwd|
      write_logout(cwd, GET_WITH_COOKIE)

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      assert_empty err
    end
  end

  private

  def write_logout(cwd, source)
    write_solution(cwd)
    write(cwd, LOGOUT_PATH, source)
  end
end
