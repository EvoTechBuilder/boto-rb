# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateStorageTest < Minitest::Test
  include GenerateCommandHelpers

  STORAGE_YML_PATH = "apps/catalogo/config/storage.yml"
  APP_PATH = "apps/catalogo/config/app.rb"
  TEST_APP_PATH = "apps/catalogo/config/environments/test/app.rb"
  PRODUCTION_APP_PATH = "apps/catalogo/config/environments/production/app.rb"
  GEMFILE_PATH = "apps/catalogo/Gemfile"
  BUNDLE_NOTE = "run `boto bundle` to install the storage gems"

  def test_local_storage_writes_the_disk_services_and_the_app_lines
    generate(%w[storage catalogo])

    assert_equal <<~OUT, @out.string
      create #{STORAGE_YML_PATH}
      update #{APP_PATH}
      create #{TEST_APP_PATH}
      update #{GEMFILE_PATH}
      #{BUNDLE_NOTE}
    OUT
    assert_includes read(STORAGE_YML_PATH), "test:\n  service: Disk\n  root: tmp/storage\n\nlocal:\n  service: Disk\n"
    assert_includes read(APP_PATH), "  app.storage :local\nend\n"
    assert_includes read(TEST_APP_PATH), "  app.storage :test\n"
    refute File.exist?(File.join(@dir, PRODUCTION_APP_PATH))
    assert_includes read(GEMFILE_PATH), %(gem "boto-rb-storage"\n)
    refute_includes read(GEMFILE_PATH), "boto-rb-storage-s3"
  end

  def test_s3_activates_the_amazon_service_and_the_s3_gem
    generate(%w[storage catalogo s3])

    assert_includes read(STORAGE_YML_PATH), "amazon:\n  service: S3\n"
    assert_includes read(STORAGE_YML_PATH), "# cloudflare:\n#   service: R2\n"
    assert_includes read(PRODUCTION_APP_PATH), "  app.storage :amazon\n"
    assert_includes read(GEMFILE_PATH), %(gem "boto-rb-storage-s3"\n)
    assert_includes @out.string, "update #{GEMFILE_PATH}\n"
  end

  def test_r2_activates_the_cloudflare_service_and_the_s3_gem
    generate(%w[storage catalogo r2])

    assert_includes read(STORAGE_YML_PATH), "cloudflare:\n  service: R2\n"
    assert_includes read(STORAGE_YML_PATH), "# amazon:\n#   service: S3\n"
    assert_includes read(PRODUCTION_APP_PATH), "  app.storage :cloudflare\n"
    assert_includes read(GEMFILE_PATH), %(gem "boto-rb-storage-s3"\n)
  end

  def test_the_cloud_services_keep_their_credentials_as_erb
    generate(%w[storage catalogo s3])

    assert_includes read(STORAGE_YML_PATH), "access_key_id: <%= credentials.dig(:aws, :access_key_id) %>\n"
    assert_includes read(STORAGE_YML_PATH), "bucket: catalogo-<%= env_name %>\n"
  end

  def test_the_note_asks_to_run_bundle_only_when_a_gem_is_added
    generate(%w[storage catalogo])
    generate(%w[storage catalogo --force])

    assert_equal 1, @out.string.scan(BUNDLE_NOTE).size
  end

  def test_an_existing_storage_yml_is_refused_until_force
    generate(%w[storage catalogo])
    error = assert_raises(Boto::CLI::Error) { generate(%w[storage catalogo r2]) }

    assert_equal "#{STORAGE_YML_PATH} already exists (use --force to overwrite)", error.message
    refute_includes read(STORAGE_YML_PATH), "\ncloudflare:\n"
  end

  def test_force_overwrites_the_storage_yml_and_keeps_the_app_lines_once
    generate(%w[storage catalogo])
    generate(%w[storage catalogo r2 --force])

    assert_includes read(STORAGE_YML_PATH), "cloudflare:\n  service: R2\n"
    assert_includes read(PRODUCTION_APP_PATH), "  app.storage :cloudflare\n"
    assert_equal 1, read(APP_PATH).scan("app.storage :local").size
    assert_equal 1, read(GEMFILE_PATH).scan(%(gem "boto-rb-storage"\n)).size
  end

  def test_an_existing_test_environment_keeps_its_settings_and_gets_the_line
    File.write(File.join(@dir, TEST_APP_PATH), <<~RUBY)
      # frozen_string_literal: true

      Boto.configure do |app|
        app.api_version :v1
      end
    RUBY

    generate(%w[storage catalogo])

    assert_equal <<~RUBY, read(TEST_APP_PATH)
      # frozen_string_literal: true

      Boto.configure do |app|
        app.api_version :v1
        app.storage :test
      end
    RUBY
  end

  def test_an_app_storage_set_to_another_service_is_refused
    File.write(File.join(@dir, APP_PATH), "Boto.configure do |app|\n  app.storage :other\nend\n")

    error = assert_raises(Boto::CLI::Error) { generate(%w[storage catalogo]) }

    assert_equal "config/app.rb already sets app.storage (change that line by hand)", error.message
    refute File.exist?(File.join(@dir, STORAGE_YML_PATH))
  end

  def test_unknown_cloud_name_is_refused
    error = assert_raises(Boto::CLI::Error) { generate(%w[storage catalogo gcs]) }

    assert_equal "unknown storage service gcs (use s3 or r2)", error.message
    refute File.exist?(File.join(@dir, STORAGE_YML_PATH))
  end

  def test_storage_takes_no_fields
    error = assert_raises(Boto::CLI::Error) { generate(%w[storage catalogo s3 name:string]) }

    assert_equal "storage takes no fields", error.message
  end

  def test_library_projects_refuse_storage
    add_library("dominio")

    error = assert_raises(Boto::CLI::Error) { generate(%w[storage dominio]) }

    assert_equal "storage is not generated for library projects (dominio uses :library)", error.message
    refute File.exist?(File.join(@dir, "libs/dominio/config/storage.yml"))
  end

  def test_spa_projects_refuse_storage
    use_botofile(<<~BOTOFILE)
      solution "shop"

      project "painel", template: :spa
    BOTOFILE

    error = assert_raises(Boto::CLI::Error) { generate(%w[storage painel s3]) }

    assert_equal "storage is not generated for spa projects (painel uses :spa)", error.message
  end
end
