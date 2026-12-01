# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::ProjectLoaderTest < Minitest::Test
  FIXTURE = File.expand_path("../../fixtures/shop", __dir__)
  PEDIDOS = 'project "pedidos", template: :webapi'
  DOMAIN_MODELS = 'project "pedidos", template: :webapi, paths: { models: "domain/models" }'
  IGNORING_LEGACY = 'project "pedidos", template: :webapi, paths: { ignore: ["legacy"] }'

  def setup
    @project = Boto::Botofile.load(File.join(FIXTURE, "Botofile")).project("domain")
    @loader = Boto::ProjectLoader.new(@project, root: FIXTURE)
  end

  def teardown
    @loader.unload
  end

  def test_setup_ignores_missing_code_directories
    @loader.setup

    assert_equal "hello ana", Domain::Greeting.call("ana")
  end

  def test_setup_loads_schemas_directory_when_present
    project = Boto::Botofile.load(File.join(FIXTURE, "Botofile")).project("orders")
    @loader = Boto::ProjectLoader.new(project, root: FIXTURE).setup

    assert_equal "Orders::GreetingSchema", Orders::GreetingSchema.name
  end

  def test_setup_loads_repositories_directory_under_the_namespace
    Dir.mktmpdir do |root|
      path = File.join(root, "apps/catalogo/repositories/thing_repository.rb")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, "class Catalogo::ThingRepository\n  def self.ok = true\nend\n")
      project = Boto::Botofile.parse("solution \"shop\"\nproject \"catalogo\", template: :webapi\n").project("catalogo")
      @loader = Boto::ProjectLoader.new(project, root: root).setup

      assert Catalogo::ThingRepository.ok
    end
  end

  def test_setup_loads_middlewares_directory_under_the_namespace
    Dir.mktmpdir do |root|
      path = File.join(root, "apps/catalogo/middlewares/request_id.rb")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, "class Catalogo::RequestId\n  def self.ok = true\nend\n")
      project = Boto::Botofile.parse("solution \"shop\"\nproject \"catalogo\", template: :webapi\n").project("catalogo")
      @loader = Boto::ProjectLoader.new(project, root: root).setup

      assert Catalogo::RequestId.ok
    end
  end

  def test_setup_twice_does_not_fail
    assert_same @loader, @loader.setup
    assert_same @loader, @loader.setup
  end

  def test_namespace_reuses_existing_module
    @loader.setup
    namespace = Boto::ProjectLoader.new(@project, root: FIXTURE).namespace

    assert_same @loader.namespace, namespace
  end

  def test_unload_removes_eager_loaded_constants
    @loader.eager_load
    assert defined?(Domain::Greeting)

    @loader.unload

    refute Domain.const_defined?(:Greeting, false)
    @loader = Boto::ProjectLoader.new(@project, root: FIXTURE).setup # teardown unloads a set-up loader
  end

  def test_unload_unregisters_even_when_zeitwerk_unload_fails
    @loader.setup
    zeitwerk = @loader.instance_variable_get(:@loader)
    unregistered = false

    with_singleton_method(zeitwerk, :unload, -> { raise "unload boom" }) do
      with_singleton_method(zeitwerk, :unregister, -> { unregistered = true }) do
        assert_raises(RuntimeError) { @loader.unload }
      end
    end

    assert unregistered
  end

  def test_setup_loads_folders_outside_the_defaults_as_namespaces
    Dir.mktmpdir do |root|
      write_file(root, "apps/pedidos/utils/money.rb", "class Pedidos::Utils::Money\n  def self.ok = true\nend\n")
      @loader = load_project(root)

      assert Pedidos::Utils::Money.ok
    end
  end

  def test_setup_loads_default_model_folder_as_a_root
    Dir.mktmpdir do |root|
      write_file(root, "apps/pedidos/models/order.rb", "class Pedidos::Order\n  def self.ok = true\nend\n")
      @loader = load_project(root)

      assert Pedidos::Order.ok
    end
  end

  def test_setup_uses_the_declared_folder_as_root_and_keeps_other_folders_as_namespaces
    Dir.mktmpdir do |root|
      write_file(root, "apps/pedidos/domain/models/order.rb", "class Pedidos::Order\n  def self.ok = true\nend\n")
      write_file(root, "apps/pedidos/domain/services/x.rb", "class Pedidos::Domain::Services::X\n  def self.ok = true\nend\n")
      write_file(root, "apps/pedidos/models/legacy.rb", "class Pedidos::Models::Legacy\n  def self.ok = true\nend\n")
      @loader = load_project(root, DOMAIN_MODELS)

      assert Pedidos::Order.ok
      assert Pedidos::Domain::Services::X.ok
      assert Pedidos::Models::Legacy.ok
    end
  end

  def test_setup_does_not_load_reserved_ignored_or_root_ruby_files
    Dir.mktmpdir do |root|
      write_file(root, "apps/pedidos/config/settings.rb", "class Pedidos::Settings; end\n")
      write_file(root, "apps/pedidos/test/order_test.rb", "class Pedidos::OrderTest; end\n")
      write_file(root, "apps/pedidos/scripts/seed.rb", "class Pedidos::Seed; end\n")
      write_file(root, "apps/pedidos/legacy/old.rb", "class Pedidos::Legacy::Old; end\n")
      write_file(root, "apps/pedidos/root_script.rb", "class Pedidos::RootScript; end\n")
      @loader = load_project(root, IGNORING_LEGACY)

      refute Pedidos.const_defined?(:Settings, false)
      refute Pedidos.const_defined?(:OrderTest, false)
      refute Pedidos.const_defined?(:Seed, false)
      refute Pedidos.const_defined?(:Legacy, false)
      refute Pedidos.const_defined?(:RootScript, false)
    end
  end

  def test_unload_and_reload_reach_files_of_extra_folders
    Dir.mktmpdir do |root|
      write_file(root, "apps/pedidos/domain/models/order.rb", "class Pedidos::Order\n  def self.ok = true\nend\n")
      @loader = load_project(root, DOMAIN_MODELS).eager_load

      assert Pedidos::Order.ok
      @loader.unload
      refute Pedidos.const_defined?(:Order, false)

      @loader = load_project(root, DOMAIN_MODELS).eager_load
      assert Pedidos::Order.ok
    end
  end

  def test_setup_refuses_a_root_linked_outside_the_project
    Dir.mktmpdir do |root|
      Dir.mktmpdir do |outside|
        write_file(outside, "order.rb", "class Pedidos::Order; end\n")
        FileUtils.mkdir_p(File.join(root, "apps/pedidos"))
        File.symlink(outside, File.join(root, "apps/pedidos/models"))

        @loader = build_loader(root)
        error = assert_raises(Boto::App::BootError) { @loader.setup }

        assert_includes error.message, %(project "pedidos")
        assert_includes error.message, "models"
      end
    end
  end

  def test_setup_refuses_an_extra_folder_linked_outside_the_project
    Dir.mktmpdir do |root|
      Dir.mktmpdir do |outside|
        write_file(outside, "money.rb", "module Pedidos::Utils::Money; end\n")
        FileUtils.mkdir_p(File.join(root, "apps/pedidos"))
        File.symlink(outside, File.join(root, "apps/pedidos/utils"))

        @loader = build_loader(root)
        error = assert_raises(Boto::App::BootError) { @loader.setup }

        assert_includes error.message, "utils"
      end
    end
  end

  private

  def write_file(root, relative, body)
    path = File.join(root, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
  end

  def build_loader(root, declaration = PEDIDOS)
    project = Boto::Botofile.parse(%(solution "shop"\n#{declaration}\n)).project("pedidos")
    Boto::ProjectLoader.new(project, root: root)
  end

  def load_project(root, declaration = PEDIDOS)
    build_loader(root, declaration).setup
  end

  # Replaces a method on one object only, and removes the replacement even if the block fails.
  def with_singleton_method(object, name, body)
    object.define_singleton_method(name, &body)
    yield
  ensure
    object.singleton_class.remove_method(name)
  end
end
