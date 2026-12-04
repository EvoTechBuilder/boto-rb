# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "support/fake_template_gem"
require "support/botofile_helpers"

class Boto::BotofileProjectsTest < Minitest::Test
  include BotofileHelpers

  def test_invalid_solution_name
    assert_invalid %(Botofile:1: invalid solution name "My Shop"), %(solution "My Shop")
  end

  def test_parses_valid_dsl_into_solution
    solution = Boto::Botofile.parse(VALID)

    assert_equal "shop", solution.name
    assert_equal %w[domain orders], solution.projects.map(&:name)
    assert_equal "apps/orders", solution.project("orders").path
    assert_equal %w[domain], solution.project("orders").refs
  end

  def test_project_line_is_captured
    assert_equal 4, Boto::Botofile.parse(VALID).project("orders").line
  end

  def test_refs_are_frozen_strings_accepting_symbols
    source = <<~BOTO
      solution "shop"
      project "domain", template: :library
      project "orders", template: :webapi, refs: [:domain]
    BOTO
    refs = Boto::Botofile.parse(source).project("orders").refs

    assert_equal %w[domain], refs
    assert_predicate refs, :frozen?
    assert_predicate refs.first, :frozen?
  end

  def test_missing_solution_has_no_line
    assert_invalid "Botofile: solution name is missing", <<~BOTO
      project "domain", template: :library
    BOTO
  end

  def test_solution_declared_twice_reports_line
    assert_invalid "Botofile:2: solution declared twice", <<~BOTO
      solution "shop"
      solution "other"
    BOTO
  end

  def test_invalid_project_name_reports_line
    assert_invalid %(Botofile:2: invalid project name "Orders"), <<~BOTO
      solution "shop"
      project "Orders", template: :library
    BOTO
  end

  def test_project_named_boto_is_reserved_for_the_telemetry_folder
    assert_invalid %(Botofile:2: project "boto" is reserved: spas keep their telemetry agent in src/api/boto/), <<~BOTO
      solution "shop"
      project "boto", template: :library
    BOTO
  end

  def test_project_named_management_ui_is_reserved_for_the_service
    assert_invalid %(Botofile:2: project "management-ui" is reserved: it names the management UI service ) +
                   "that `boto deploy` runs in production", <<~BOTO
                     solution "shop"
                     project "management-ui", template: :library
                   BOTO
  end

  def test_duplicate_project_name_reports_second_declaration_line
    assert_invalid %(Botofile:3: duplicate project "domain"), <<~BOTO
      solution "shop"
      project "domain", template: :library
      project "domain", template: :library
    BOTO
  end

  def test_same_namespace_with_extra_underscores_reports_second_declaration_line
    assert_invalid %(Botofile:3: project "foo__bar" has the same namespace FooBar as project "foo_bar"), <<~BOTO
      solution "shop"
      project "foo_bar", template: :library
      project "foo__bar", template: :library
    BOTO
  end

  def test_same_namespace_with_trailing_underscore_is_refused
    assert_invalid %(Botofile:3: project "foo_bar_" has the same namespace FooBar as project "foo_bar"), <<~BOTO
      solution "shop"
      project "foo_bar", template: :library
      project "foo_bar_", template: :library
    BOTO
  end

  def test_same_namespace_with_digit_after_underscore_is_refused
    assert_invalid %(Botofile:3: project "foo1bar" has the same namespace Foo1bar as project "foo_1bar"), <<~BOTO
      solution "shop"
      project "foo_1bar", template: :library
      project "foo1bar", template: :library
    BOTO
  end

  def test_different_namespaces_differing_only_in_case_are_valid
    source = <<~BOTO
      solution "shop"
      project "foo_bar", template: :library
      project "foobar", template: :library
    BOTO

    assert_equal %w[foo_bar foobar], Boto::Botofile.parse(source).projects.map(&:name)
  end

  def test_unknown_template_reports_line_and_available_templates
    error = assert_raises(Boto::Botofile::InvalidError) { Boto::Botofile.parse(<<~BOTO) }
      solution "shop"
      project "domain", template: :foo
    BOTO

    # Template gems in the bundle can add names to the list, so only the official ones are checked.
    assert_match(/\ABotofile:2: unknown template :foo \(available: .*library, microservice, spa, web, webapi, worker/,
                 error.message)
    assert error.message.end_with?("is its gem in the Gemfile?)")
  end

  def test_template_declared_by_a_gem_is_accepted
    gem = FakeTemplateGem.new
    gem.write("demo", %(Boto::Template.define(:demo) { |t| t.folder "apps"; t.http true }\n))
    gem.activate

    solution = Boto::Botofile.parse(%(solution "shop"\nproject "x", template: :demo\n))

    assert_equal "apps/x", solution.project("x").path
  ensure
    gem&.cleanup
  end

  def test_existing_fixture_botofiles_are_still_valid
    Dir.glob(File.expand_path("../../../fixtures/*/Botofile", __dir__)).each do |path|
      assert_kind_of Boto::Solution, Boto::Botofile.load(path), path
    end
  end

  def test_load_reads_file_and_uses_its_path_in_errors
    Dir.mktmpdir do |dir|
      path = File.join(dir, "Botofile")
      File.write(path, VALID)
      assert_equal %w[domain orders], Boto::Botofile.load(path).projects.map(&:name)

      File.write(path, "solution \"shop\"\nproject \"Bad\", template: :library\n")
      error = assert_raises(Boto::Botofile::InvalidError) { Boto::Botofile.load(path) }
      assert_equal %(#{path}:2: invalid project name "Bad"), error.message
    end
  end

  def test_unknown_call_in_project_block_reports_line
    assert_invalid %(Botofile:3: unknown project option "solution"), <<~BOTO
      solution "shop"
      project "legado", template: :webapi do
        solution "other"
      end
    BOTO
  end
end
