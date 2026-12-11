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
  HOME_VIEW_PATH = "apps/painel/src/views/home/index.rb"
  HOME_TEMPLATE_PATH = "apps/painel/src/views/home/index.html.erb"

  ROUTED_HOME = <<~RUBY
    class Painel::Home::Index < Boto::Endpoint
      get "/"
    end
  RUBY

  UNROUTED_HOME = <<~RUBY
    class Painel::Home::Index < Boto::Endpoint
    end
  RUBY

  HOME_VIEW = <<~RUBY
    class Painel::Views::Home::Index < Boto::View
    end
  RUBY

  SERVER_READ_VIEW = <<~RUBY
    class Painel::Views::Home::Index < Boto::View
      state :items, [Integer], default: []
    end
  RUBY

  def test_a_page_without_a_route_is_pointed_out_by_check_without_failing
    Dir.mktmpdir do |cwd|
      write_web_solution(cwd, UNROUTED_HOME)

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 1 project\n", out
      assert_includes err, "painel: src/endpoints/home/index.rb has no route, but src/views/home/index.rb renders it"
    end
  end

  def test_a_routed_page_is_not_pointed_out
    Dir.mktmpdir do |cwd|
      write_web_solution(cwd, ROUTED_HOME)

      _status, _out, err = check_result(cwd)

      refute_includes err, "has no route"
    end
  end

  def test_a_read_the_browser_cannot_run_is_pointed_out_with_its_file_and_line
    Dir.mktmpdir do |cwd|
      write_web_solution(cwd, ROUTED_HOME, SERVER_READ_VIEW)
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

  def test_a_view_that_reaches_an_operation_of_a_ref_fails_check
    Dir.mktmpdir do |cwd|
      write(cwd, "Botofile", "solution \"shop\"\nproject \"sales\", template: :webapi\n" \
                             "project \"painel\", template: :web, refs: %w[sales]\n")
      write(cwd, "apps/sales/src/operations/products/list.rb", "class Sales::Products::List < Boto::Operation\nend\n")
      write(cwd, "apps/painel/src/views/home/index.rb",
            "class Painel::Views::Home::Index < Boto::View\n  def mount = Sales::Products::List.call\nend\n")

      status, _out, err = check_result(cwd)

      assert_equal 1, status
      assert_includes err, "painel: src/views/home/index.rb:2 uses Sales::Products::List"
    end
  end

  def test_a_layout_asking_a_missing_asset_fails_check
    Dir.mktmpdir do |cwd|
      write_web_solution(cwd, ROUTED_HOME)
      write(cwd, "apps/painel/src/views/_layouts/application.html.erb", "<%= asset_path(\"nao.svg\") %>\n")

      status, _out, err = check_result(cwd)

      assert_equal 1, status
      assert_includes err, "painel: src/views/_layouts/application.html.erb:1 asks asset_path(\"nao.svg\"), " \
                           "but src/assets/nao.svg is not served"
    end
  end

  def test_two_components_with_the_same_selector_fail_check
    Dir.mktmpdir do |cwd|
      write_web_solution(cwd, ROUTED_HOME)
      write(cwd, "apps/painel/src/components/card.rb", card_component("Card"))
      write(cwd, "apps/painel/src/components/other.rb", card_component("Other"))

      status, _out, err = check_result(cwd)

      assert_equal 1, status
      assert_includes err, "painel: its views and components cannot be listed (selector \"card\" is declared twice"
    end
  end

  def test_a_file_the_web_project_does_not_serve_is_pointed_out_by_check_without_failing
    Dir.mktmpdir do |cwd|
      write_web_solution(cwd, ROUTED_HOME)
      write(cwd, "apps/painel/src/assets/notes.txt", "notes\n")

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      assert_includes err, "painel: src/assets/notes.txt is not served"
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

  def write_web_solution(cwd, endpoint, view = HOME_VIEW)
    write(cwd, "Botofile", WEB_BOTOFILE)
    write(cwd, HOME_PATH, endpoint)
    write(cwd, HOME_VIEW_PATH, view)
    write(cwd, HOME_TEMPLATE_PATH, "<h1>Home</h1>\n")
  end

  def card_component(name)
    "class Painel::Components::#{name} < Boto::Component\n  selector \"card\"\nend\n"
  end
end
