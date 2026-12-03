# frozen_string_literal: true

require "test_helper"
require "support/add_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::AddRegistryTest < Minitest::Test
  include AddCommandHelpers

  def test_underscored_name_gets_camel_case_namespace
    with_solution do |dir|
      add_command(%w[webapi order_items], cwd: dir).call

      assert_includes read(dir, "apps/order_items/test/config/health_test.rb"), "class OrderItemsHealthTest"
    end
  end

  def test_unknown_template_lists_the_registry
    with_solution do |dir|
      error = assert_raises(Boto::CLI::Error) { add_command(%w[nope x], cwd: dir).call }
      assert_equal Boto::Templates.unknown_message("nope"), error.message
    end
  end

  def test_gem_template_generates_files_and_declares_project
    with_solution do |dir|
      out = StringIO.new
      assert_equal 0, add_command(%w[demo x], cwd: dir, out: out).call

      assert_equal "namespace=X refs=[] template=:demo\n", read(dir, "apps/x/config/app.rb")
      assert_includes out.string, "create apps/x/config/app.rb"
      assert_includes read(dir, "Botofile"), %(project "x", template: :demo)
    end
  end

  def test_refs_are_written_to_the_botofile_and_the_templates
    with_solution do |dir|
      add_command(%w[library dominio], cwd: dir).call
      add_command(%w[library faturas], cwd: dir).call

      add_command(%w[demo pedidos --refs dominio,faturas], cwd: dir).call

      assert_includes read(dir, "Botofile"), %(project "pedidos", template: :demo, refs: %w[dominio faturas])
      assert_equal "namespace=Pedidos refs=[\"dominio\", \"faturas\"] template=:demo\n",
                   read(dir, "apps/pedidos/config/app.rb")
      assert_equal %w[dominio faturas pedidos], projects(dir)
    end
  end

  def test_help_lists_only_templates_with_files
    help = Boto::CLI::Commands::Add.help

    assert_includes help, "Usage: boto add <template> <name> [--refs a,b]"
    # Other gems in the bundle (boto-rb-gateway) add their templates too, so check the ones this test owns.
    templates = help[/Templates: (.*)$/, 1].split(", ")
    assert_empty %w[demo library webapi] - templates
    refute_includes help, "worker"
  end

  def test_botofile_without_final_newline_stays_valid
    with_solution do |dir|
      File.write(File.join(dir, "Botofile"), %(solution "shop"))

      add_command(%w[webapi api], cwd: dir).call

      assert_equal %w[api], projects(dir)
    end
  end
end
