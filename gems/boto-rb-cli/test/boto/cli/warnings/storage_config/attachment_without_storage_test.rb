# frozen_string_literal: true

require "test_helper"
require "support/storage_config_helpers"

class Boto::CLI::Warnings::StorageConfig::AttachmentWithoutStorageTest < Minitest::Test
  include StorageConfigHelpers

  ATTACHMENT_MODEL = "class Orders::Product < Boto::Model\n  field :image, Boto::Attachment\nend\n"
  PLAIN_MODEL = "class Orders::Product < Boto::Model\n  field :name, String\nend\n"
  WARNING = "orders: models uses Boto::Attachment, but there is no config/storage.yml to keep the files"

  def test_model_with_an_attachment_and_no_storage_yml_warns
    assert_equal [WARNING], warnings_for(:webapi, ATTACHMENT_MODEL)
  end

  def test_model_without_an_attachment_is_quiet
    assert_empty warnings_for(:webapi, PLAIN_MODEL)
  end

  def test_library_is_left_out
    assert_empty warnings_for(:library, ATTACHMENT_MODEL)
  end

  private

  def warnings_for(template, model)
    Dir.mktmpdir do |dir|
      write(dir, "models/product.rb", model)
      project = Boto::Project.new(name: "orders", template: template, refs: [], line: 1)
      Boto::CLI::Warnings::StorageConfig::AttachmentWithoutStorage.new(project: project, dir: dir).warnings
    end
  end
end
