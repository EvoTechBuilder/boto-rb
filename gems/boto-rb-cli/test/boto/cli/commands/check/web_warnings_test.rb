# frozen_string_literal: true

require "test_helper"
require "support/check_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::CheckWebWarningsTest < Minitest::Test
  include CheckCommandHelpers

  WEB_BOTOFILE = <<~BOTOFILE
    solution "shop"
    project "painel", template: :web
  BOTOFILE

  HOME_PATH = "apps/painel/src/endpoints/home/index.rb"
  HOME_TEMPLATE_PATH = "apps/painel/src/views/home/index.html.erb"

  ROUTED_HOME = <<~RUBY
    class Painel::Home::Index < Boto::PageEndpoint
      get "/"
    end
  RUBY

  UNROUTED_HOME = <<~RUBY
    class Painel::Home::Index < Boto::PageEndpoint
    end
  RUBY

  SERVER_READ_HOME = <<~RUBY
    class Painel::Home::Index < Boto::PageEndpoint
      get "/"
      state :items, [Integer], default: []
    end
  RUBY

  def test_a_page_without_a_route_is_pointed_out_by_check_without_failing
    Dir.mktmpdir do |cwd|
      write_web_solution(cwd, UNROUTED_HOME)

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 1 project\n", out
      assert_includes err, "painel: src/endpoints/home/index.rb defines a view without a route"
    end
  end

  def test_a_routed_page_is_not_pointed_out
    Dir.mktmpdir do |cwd|
      write_web_solution(cwd, ROUTED_HOME)

      _status, _out, err = check_result(cwd)

      refute_includes err, "without a route"
    end
  end

  def test_a_read_the_browser_cannot_run_is_pointed_out_with_its_file_and_line
    Dir.mktmpdir do |cwd|
      write_web_solution(cwd, SERVER_READ_HOME)
      write(cwd, HOME_TEMPLATE_PATH, "<p><%= Painel::Shipping.quote(items) %></p>\n")

      _status, _out, err = check_result(cwd)

      assert_includes err, "painel: src/views/home/index.html.erb:1 reads Painel::Shipping.quote(items) on the server"
    end
  end

  def test_a_template_no_page_renders_is_pointed_out_by_check
    Dir.mktmpdir do |cwd|
      write_web_solution(cwd, ROUTED_HOME)
      write(cwd, "apps/painel/src/views/old/index.html.erb", "<p>Old</p>\n")

      _status, _out, err = check_result(cwd)

      assert_includes err, "painel: src/views/old/index.html.erb is a template that no page renders"
    end
  end

  def test_pubsub_in_memory_with_several_production_processes_is_pointed_out_for_a_web_project
    Dir.mktmpdir do |cwd|
      write_web_solution(cwd, ROUTED_HOME)
      write(cwd, "apps/painel/config/plugins.rb", "Boto::Plugin.configure do |plugin|\n  plugin.use :pubsub\nend\n")
      write(cwd, "apps/painel/.env.production", "BOTO_PROCESSES=2\n")

      _status, _out, err = check_result(cwd)

      assert_includes err, format(Boto::CLI::Warnings::MemoryPubSub::MESSAGE, project: "painel", value: "2")
    end
  end

  def test_a_solution_without_a_web_project_has_no_web_warnings
    Dir.mktmpdir do |cwd|
      write_solution(cwd)

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      refute_includes err, "could not be checked"
    end
  end

  private

  def write_web_solution(cwd, home)
    write(cwd, "Botofile", WEB_BOTOFILE)
    write(cwd, HOME_PATH, home)
    write(cwd, HOME_TEMPLATE_PATH, "<h1>Home</h1>\n")
  end
end
