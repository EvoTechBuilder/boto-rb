# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "support/fake_template_gem"

class Boto::BotofileTest < Minitest::Test
  VALID = <<~BOTO
    solution "shop"

    project "domain", template: :library
    project "orders", template: :webapi, refs: %w[domain]
  BOTO

  def assert_invalid(expected, source)
    error = assert_raises(Boto::Botofile::InvalidError) { Boto::Botofile.parse(source) }
    assert_equal expected, error.message
  end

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

  def test_unknown_reference_reports_line_of_referencing_project
    assert_invalid %(Botofile:3: unknown reference "x"), <<~BOTO
      solution "shop"
      project "domain", template: :library
      project "orders", template: :webapi, refs: %w[x]
    BOTO
  end

  def test_self_reference_reports_line
    assert_invalid %(Botofile:2: project "domain" references itself), <<~BOTO
      solution "shop"
      project "domain", template: :library, refs: %w[domain]
    BOTO
  end

  def test_duplicate_reference_reports_line
    assert_invalid %(Botofile:3: duplicate reference "domain"), <<~BOTO
      solution "shop"
      project "domain", template: :library
      project "orders", template: :webapi, refs: %w[domain domain]
    BOTO
  end

  def test_frontend_can_reference_http_project
    solution = Boto::Botofile.parse(<<~BOTO)
      solution "shop"
      project "orders", template: :webapi
      project "painel", template: :spa, refs: %w[orders]
    BOTO

    assert_equal %w[orders], solution.project("painel").refs
  end

  def test_frontend_cannot_reference_library_and_reports_line
    assert_invalid %(Botofile:3: spa "painel" can only reference HTTP projects, "domain" is library), <<~BOTO
      solution "shop"
      project "domain", template: :library
      project "painel", template: :spa, refs: %w[domain]
    BOTO
  end

  def test_frontend_cannot_reference_gateway_that_mounts_refs
    gem = FakeTemplateGem.new
    gem.write("proxy", %(Boto::Template.define(:proxy) { |t| t.folder "apps"; t.http true; t.mounts_refs true }\n))
    gem.activate

    assert_invalid %(Botofile:4: spa "painel" cannot reference the gateway "gateway": reference its services), <<~BOTO
      solution "shop"
      project "orders", template: :webapi
      project "gateway", template: :proxy, refs: %w[orders]
      project "painel", template: :spa, refs: %w[gateway]
    BOTO
  ensure
    gem&.cleanup
  end

  def test_frontend_reference_declared_after_frontend_is_checked
    assert_invalid %(Botofile:2: spa "painel" can only reference HTTP projects, "domain" is library), <<~BOTO
      solution "shop"
      project "painel", template: :spa, refs: %w[domain]
      project "domain", template: :library
    BOTO
  end

  def test_cycle_is_reported_without_line
    assert_invalid "Botofile: cycle detected: a -> b -> a", <<~BOTO
      solution "shop"
      project "a", template: :library, refs: %w[b]
      project "b", template: :library, refs: %w[a]
    BOTO
  end

  def test_generators_default_to_true_without_declaration
    solution = Boto::Botofile.parse(VALID)

    assert solution.generate_tests?("domain")
  end

  def test_solution_generators_apply_to_every_project
    source = <<~BOTO
      solution "shop"
      generators tests: false
      project "domain", template: :library
      project "orders", template: :webapi, refs: %w[domain]
    BOTO
    solution = Boto::Botofile.parse(source)

    refute solution.generate_tests?("domain")
    refute solution.generate_tests?("orders")
  end

  def test_project_generators_override_solution_default
    source = <<~BOTO
      solution "shop"
      generators tests: false
      project "catalogo", template: :webapi, generators: { tests: true }
      project "dominio", template: :library
    BOTO
    solution = Boto::Botofile.parse(source)

    assert solution.generate_tests?("catalogo")
    refute solution.generate_tests?("dominio")
  end

  def test_project_generators_false_with_default_solution
    source = <<~BOTO
      solution "shop"
      project "dominio", template: :library, generators: { tests: false }
      project "orders", template: :webapi
    BOTO
    solution = Boto::Botofile.parse(source)

    refute solution.generate_tests?("dominio")
    assert solution.generate_tests?("orders")
  end

  def test_generators_value_must_be_boolean_and_reports_line
    assert_invalid "Botofile:2: generators tests: must be true or false", <<~BOTO
      solution "shop"
      generators tests: "no"
    BOTO
  end

  def test_generators_declared_twice_reports_line
    assert_invalid "Botofile:3: generators declared twice", <<~BOTO
      solution "shop"
      generators tests: false
      generators tests: true
    BOTO
  end

  def test_unknown_project_generators_option_reports_line
    assert_invalid %(Botofile:2: unknown generators option "orm"), <<~BOTO
      solution "shop"
      project "orders", template: :webapi, generators: { orm: :x }
    BOTO
  end

  def test_project_generators_value_must_be_boolean_and_reports_line
    assert_invalid "Botofile:2: generators tests: must be true or false", <<~BOTO
      solution "shop"
      project "orders", template: :webapi, generators: { tests: 1 }
    BOTO
  end

  def test_project_generators_must_be_a_hash_and_reports_line
    assert_invalid "Botofile:2: generators must be a Hash", <<~BOTO
      solution "shop"
      project "orders", template: :webapi, generators: "x"
    BOTO
  end

  def test_existing_fixture_botofiles_are_still_valid
    Dir.glob(File.expand_path("../../fixtures/*/Botofile", __dir__)).each do |path|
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

  def test_ids_and_database_default_without_declaration
    solution = Boto::Botofile.parse(VALID)

    assert_equal [:integer, :sqlite], [solution.ids, solution.database]
    assert_equal [:integer, :sqlite], [solution.project("orders").ids, solution.project("orders").database]
  end

  def test_solution_ids_and_database_apply_to_projects_without_block
    source = <<~BOTO
      solution "shop"
      ids :uuid_v7
      database :sqlite
      project "domain", template: :library
    BOTO
    solution = Boto::Botofile.parse(source)

    assert_equal [:uuid_v7, :sqlite], [solution.ids, solution.database]
    assert_equal [:uuid_v7, :sqlite], [solution.project("domain").ids, solution.project("domain").database]
  end

  def test_project_block_overrides_solution_and_other_projects_keep_inheriting
    source = <<~BOTO
      solution "shop"
      ids :uuid_v7
      database :sqlite
      project "legado", template: :webapi do
        ids :integer
        database :mysql
      end
      project "catalogo", template: :webapi
    BOTO
    solution = Boto::Botofile.parse(source)

    assert_equal [:uuid_v7, :sqlite], [solution.ids, solution.database]
    assert_equal [:integer, :mysql], [solution.project("legado").ids, solution.project("legado").database]
    assert_equal [:uuid_v7, :sqlite], [solution.project("catalogo").ids, solution.project("catalogo").database]
  end

  def test_project_block_generators_tests_false
    source = <<~BOTO
      solution "shop"
      project "legado", template: :webapi do
        generators tests: false
      end
      project "catalogo", template: :webapi
    BOTO
    solution = Boto::Botofile.parse(source)

    refute solution.generate_tests?("legado")
    assert solution.generate_tests?("catalogo")
  end

  def test_invalid_solution_ids_lists_valid_values
    assert_invalid "Botofile:2: ids: must be one of integer, uuid_v7, uuid_v4", <<~BOTO
      solution "shop"
      ids :uuid
    BOTO
  end

  def test_invalid_solution_database_lists_valid_values
    assert_invalid "Botofile:2: database: must be one of postgres, sqlite, mysql", <<~BOTO
      solution "shop"
      database :oracle
    BOTO
  end

  def test_solution_ids_declared_twice_reports_line
    assert_invalid "Botofile:3: ids declared twice", <<~BOTO
      solution "shop"
      ids :integer
      ids :uuid_v4
    BOTO
  end

  def test_solution_database_declared_twice_reports_line
    assert_invalid "Botofile:3: database declared twice", <<~BOTO
      solution "shop"
      database :postgres
      database :sqlite
    BOTO
  end

  def test_invalid_ids_in_project_block_reports_line
    assert_invalid "Botofile:3: ids: must be one of integer, uuid_v7, uuid_v4", <<~BOTO
      solution "shop"
      project "legado", template: :webapi do
        ids :uuid_v9
      end
    BOTO
  end

  def test_ids_declared_twice_in_project_block_reports_line
    assert_invalid "Botofile:4: ids declared twice", <<~BOTO
      solution "shop"
      project "legado", template: :webapi do
        ids :integer
        ids :uuid_v7
      end
    BOTO
  end

  def test_database_declared_twice_in_project_block_reports_line
    assert_invalid "Botofile:4: database declared twice", <<~BOTO
      solution "shop"
      project "legado", template: :webapi do
        database :mysql
        database :sqlite
      end
    BOTO
  end

  def test_unknown_call_in_project_block_reports_line
    assert_invalid %(Botofile:3: unknown project option "solution"), <<~BOTO
      solution "shop"
      project "legado", template: :webapi do
        solution "other"
      end
    BOTO
  end

  def test_project_block_generators_value_must_be_boolean_and_reports_line
    assert_invalid "Botofile:3: generators tests: must be true or false", <<~BOTO
      solution "shop"
      project "legado", template: :webapi do
        generators tests: "no"
      end
    BOTO
  end

  def test_generators_on_project_line_and_in_block_is_refused_at_block_line
    assert_invalid "Botofile:3: generators declared twice", <<~BOTO
      solution "shop"
      project "legado", template: :webapi, generators: { tests: false } do
        generators tests: true
      end
    BOTO
  end

  def test_paths_keyword_sets_project_folders
    source = <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { models: "domain/models", ignore: %w[scripts] }
    BOTO
    paths = Boto::Botofile.parse(source).project("pedidos").paths

    assert_equal({ models: "domain/models", ignore: %w[scripts] }, paths)
    assert_predicate paths, :frozen?
    assert_predicate paths[:models], :frozen?
  end

  def test_paths_block_sets_project_folders
    source = <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi do
        paths models: "domain/models", migrations: "infra/db/migrations"
      end
    BOTO

    assert_equal({ models: "domain/models", migrations: "infra/db/migrations" },
                 Boto::Botofile.parse(source).project("pedidos").paths)
  end

  def test_paths_default_to_empty_without_declaration
    assert_equal({}, Boto::Botofile.parse(VALID).project("orders").paths)
  end

  def test_paths_migrations_may_live_under_db
    source = <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { migrations: "db/schema" }
    BOTO

    assert_equal({ migrations: "db/schema" }, Boto::Botofile.parse(source).project("pedidos").paths)
  end

  def test_paths_declared_on_keyword_and_block_is_refused_at_block_line
    assert_invalid "Botofile:3: paths declared twice", <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { models: "domain" } do
        paths schemas: "contratos"
      end
    BOTO
  end

  def test_paths_declared_twice_in_block_reports_line
    assert_invalid "Botofile:4: paths declared twice", <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi do
        paths models: "domain"
        paths schemas: "contratos"
      end
    BOTO
  end

  def test_paths_must_be_a_hash_and_reports_line
    assert_invalid "Botofile:2: paths must be a Hash", <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: "domain"
    BOTO
  end

  def test_paths_unknown_option_reports_line
    assert_invalid %(Botofile:2: unknown paths option "views"), <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { views: "views" }
    BOTO
  end

  def test_paths_value_must_be_a_string_and_reports_line
    assert_invalid "Botofile:3: paths models: must be a String", <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi do
        paths models: :domain
      end
    BOTO
  end

  def test_paths_ignore_must_be_a_list_of_strings_and_reports_line
    assert_invalid "Botofile:2: paths ignore: must be a list of folders", <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { ignore: "scripts" }
    BOTO
  end

  def test_paths_folder_must_be_relative_without_parent_reports_line
    assert_invalid %(Botofile:2: paths models: "../outro/models" must be a relative folder inside the project), <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { models: "../outro/models" }
    BOTO
  end

  def test_paths_folder_must_not_be_absolute_and_reports_line
    assert_invalid %(Botofile:2: paths models: "/tmp/models" must be a relative folder inside the project), <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { models: "/tmp/models" }
    BOTO
  end

  def test_paths_folder_must_not_be_the_project_itself_or_have_empty_segments
    ['.', 'domain/./models', 'domain//models'].each do |folder|
      assert_invalid %(Botofile:2: paths models: "#{folder}" must be a relative folder inside the project), <<~BOTO
        solution "shop"
        project "pedidos", template: :webapi, paths: { models: "#{folder}" }
      BOTO
    end
  end

  def test_paths_ignore_entries_must_be_relative_and_report_line
    assert_invalid %(Botofile:2: paths ignore: "../x" must be a relative folder inside the project), <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { ignore: %w[../x] }
    BOTO
  end

  def test_paths_folder_in_reserved_dir_reports_line
    assert_invalid %(Botofile:2: paths models: "config/models" is a reserved folder), <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { models: "config/models" }
    BOTO
  end

  def test_paths_migrations_outside_db_in_reserved_dir_reports_line
    assert_invalid %(Botofile:2: paths migrations: "test/migrations" is a reserved folder), <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { migrations: "test/migrations" }
    BOTO
  end

  def test_paths_two_kinds_on_same_folder_reports_line
    assert_invalid %(Botofile:2: paths models and schemas use the same folder "domain"), <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { models: "domain", schemas: "domain" }
    BOTO
  end

  def test_paths_kind_moved_onto_default_folder_of_another_kind_reports_line
    assert_invalid %(Botofile:2: paths models and schemas use the same folder "schemas"), <<~BOTO
      solution "shop"
      project "pedidos", template: :webapi, paths: { models: "schemas" }
    BOTO
  end
end
