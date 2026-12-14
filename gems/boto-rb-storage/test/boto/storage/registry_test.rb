# frozen_string_literal: true

require "test_helper"

class RegistryTest < Minitest::Test
  PATH = "config/storage.yml"
  PROJECT_DIR = "/projects/catalogo"
  LOCAL = "local:\n  service: Disk\n  root: storage\n"
  TEST = "test:\n  service: Disk\n  root: tmp/test\n"
  AMAZON_MISSING_ENV = "amazon:\n  service: Disk\n  root: <%= env.fetch(\"FALTA\") %>\n"
  MIRROR = "mirror:\n  service: Mirror\n  primary: local\n  mirrors: [ amazon ]\n"

  def test_default_is_built_from_the_app_storage_name
    registry = build_registry("#{LOCAL}#{TEST}", default: :local)

    assert_instance_of Boto::Storage::DiskService, registry.default
    assert_equal "local", registry.default.name
  end

  def test_relative_root_is_resolved_by_the_project_folder
    registry = build_registry(LOCAL, default: :local)

    assert_equal "/projects/catalogo/storage", registry.default.root
  end

  def test_missing_app_storage_lists_the_declared_names
    error = assert_raises(Boto::Storage::ConfigError) { build_registry("#{LOCAL}#{TEST}", default: nil) }

    assert_includes error.message, "app.storage is not set"
    assert_includes error.message, "local, test"
  end

  def test_app_storage_outside_the_file_lists_the_declared_names
    error = assert_raises(Boto::Storage::ConfigError) { build_registry("#{LOCAL}#{TEST}", default: :nope) }

    assert_includes error.message, ":nope is not declared"
    assert_includes error.message, "local, test"
  end

  def test_fetch_of_a_name_outside_the_file_raises
    registry = build_registry(LOCAL, default: :local)
    error = assert_raises(Boto::Storage::UnknownService) { registry.fetch(:nope) }

    assert_includes error.message, "nope"
  end

  def test_fetch_returns_the_same_instance_each_time
    registry = build_registry("#{LOCAL}#{TEST}", default: :local)

    assert_same registry.fetch(:test), registry.fetch("test")
  end

  def test_unknown_option_of_the_default_raises_with_path_service_and_key
    text = "local:\n  service: Disk\n  root: storage\n  bucket: x\n"
    error = assert_raises(Boto::Storage::ConfigError) { build_registry(text, default: :local) }

    assert_includes error.message, PATH
    assert_includes error.message, "local"
    assert_includes error.message, "bucket"
  end

  def test_missing_variable_of_a_service_that_is_not_used_does_not_stop_the_boot
    registry = build_registry("#{LOCAL}#{AMAZON_MISSING_ENV}", default: :local)

    assert_equal "local", registry.default.name
  end

  def test_missing_variable_of_a_service_stops_it_on_fetch_with_path_name_and_key
    registry = build_registry("#{LOCAL}#{AMAZON_MISSING_ENV}", default: :local)
    error = assert_raises(Boto::Storage::ConfigError) { registry.fetch(:amazon) }

    assert_equal %(#{PATH}: amazon: key not found: "FALTA"), error.message
  end

  def test_missing_variable_of_the_default_stops_the_boot
    error = assert_raises(Boto::Storage::ConfigError) { build_registry(AMAZON_MISSING_ENV, default: :amazon) }

    assert_equal %(#{PATH}: amazon: key not found: "FALTA"), error.message
  end

  def test_mirror_as_default_builds_the_primary_and_the_mirrors
    text = "#{LOCAL}amazon:\n  service: Disk\n  root: bucket\n#{MIRROR}"
    registry = build_registry(text, default: :mirror)

    assert_instance_of Boto::Storage::MirrorService, registry.default
    assert_equal "local", registry.default.name
    # The Mirror takes the primary's name, so "local" shows up for the Mirror and for the primary.
    assert_equal %w[amazon local local], registry.services_in_use.map(&:name).sort
  end

  def test_missing_variable_of_a_mirror_part_stops_the_boot
    text = "#{LOCAL}#{AMAZON_MISSING_ENV}#{MIRROR}"
    error = assert_raises(Boto::Storage::ConfigError) { build_registry(text, default: :mirror) }

    assert_includes error.message, "amazon: key not found"
  end

  def test_services_in_use_has_the_default_then_the_fetched_ones
    registry = build_registry("#{LOCAL}#{TEST}", default: :local)

    assert_equal ["local"], registry.services_in_use.map(&:name)

    registry.fetch(:test)

    assert_equal %w[local test], registry.services_in_use.map(&:name)
  end

  def test_path_defaults_to_the_storage_route
    assert_equal "/_boto/storage", build_registry(LOCAL, default: :local).path
  end

  def test_path_is_the_one_of_the_default_service
    registry = build_registry("local:\n  service: Disk\n  root: storage\n  path: /files\n", default: :local)

    assert_equal "/files", registry.path
  end

  def test_service_with_another_path_than_the_default_raises_when_fetched
    text = "#{LOCAL}other:\n  service: Disk\n  root: x\n  path: /other\n"
    registry = build_registry(text, default: :local)
    error = assert_raises(Boto::Storage::ConfigError) { registry.fetch(:other) }

    assert_includes error.message, "other serves its URLs at /other"
  end

  def test_mirror_part_with_another_path_than_the_default_raises_at_the_boot
    text = "#{LOCAL}amazon:\n  service: Disk\n  root: x\n  path: /other\n#{MIRROR}"

    assert_raises(Boto::Storage::ConfigError) { build_registry(text, default: :mirror) }
  end

  private

  def build_registry(text, default:)
    config = Boto::Storage::ConfigFile.parse(text, path: PATH, env: {}, env_name: "test")
    Boto::Storage::Registry.new(config: config, default: default, project_dir: PROJECT_DIR, path: PATH)
  end
end
