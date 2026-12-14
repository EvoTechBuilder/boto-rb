# frozen_string_literal: true

require "test_helper"
require "support/storage_config_helpers"

class Boto::CLI::Warnings::StorageConfig::PlacementTest < Minitest::Test
  include StorageConfigHelpers

  MESSAGE = Boto::CLI::Warnings::StorageConfig::Placement::MESSAGE

  def test_library_with_storage_yml_fails
    assert_equal [format(MESSAGE, name: "domain", template: "library")], failures_of(:library, LOCAL_DISK)
  end

  def test_spa_with_storage_yml_fails
    assert_equal [format(MESSAGE, name: "domain", template: "spa")], failures_of(:spa, LOCAL_DISK)
  end

  def test_http_project_with_storage_yml_is_fine
    assert_empty failures_of(:webapi, LOCAL_DISK)
  end

  def test_library_without_storage_yml_is_fine
    assert_empty failures_of(:library, nil)
  end

  private

  def failures_of(template, text)
    Dir.mktmpdir do |root|
      project = Boto::Project.new(name: "domain", template: template, refs: [], line: 1)
      services = services_in(root, project, text)
      Boto::CLI::Warnings::StorageConfig::Placement.new(project: project, services: services).failures
    end
  end
end
