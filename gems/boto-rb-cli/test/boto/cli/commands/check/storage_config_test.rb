# frozen_string_literal: true

require "test_helper"
require "support/check_command_helpers"
require "support/storage_config_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::CheckStorageConfigTest < Minitest::Test
  include CheckCommandHelpers
  include StorageConfigHelpers

  DISK_IN_PRODUCTION = format(Boto::CLI::Warnings::StorageConfig::ProductionDisk::DISK_MESSAGE,
                              name: "orders", storage: "local")
  UNKNOWN_NAME = "orders: app.storage :amazon (development, test, production) names no service " \
                 "in apps/orders/config/storage.yml"
  S3_UNDECLARED = "apps/orders/config/storage.yml uses S3, from \"boto-rb-storage-s3\", which apps/orders/Gemfile " \
                  "does not declare (nor its refs).\n" \
                  "Add `gem \"boto-rb-storage-s3\"` to apps/orders/Gemfile and run `boto bundle`."
  S3_GEMFILE = %(source "https://rubygems.org"\ngem "boto-rb-storage"\ngem "boto-rb-storage-s3"\n)
  LIBRARY_STORAGE = "domain: a library has no storage: move config/storage.yml to the project that stores the " \
                    "files"

  def test_a_clean_storage_config_is_quiet
    Dir.mktmpdir do |cwd|
      storage_solution(cwd, AMAZON_S3, production: "amazon", gemfile: S3_GEMFILE)

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_includes out, "No isolation violations"
      assert_empty err
    end
  end

  def test_disk_in_production_warns_without_failing
    Dir.mktmpdir do |cwd|
      storage_solution(cwd, LOCAL_DISK, production: "local")

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "#{DISK_IN_PRODUCTION}\n", err
    end
  end

  def test_service_whose_gem_is_not_declared_fails
    Dir.mktmpdir do |cwd|
      storage_solution(cwd, AMAZON_S3, production: "amazon")

      status, _out, err = check_result(cwd)

      assert_equal 1, status
      assert_includes err, S3_UNDECLARED
    end
  end

  def test_app_storage_naming_a_missing_service_fails
    Dir.mktmpdir do |cwd|
      storage_solution(cwd, LOCAL_DISK, development: "amazon")

      status, _out, err = check_result(cwd)

      assert_equal 1, status
      assert_includes err, UNKNOWN_NAME
    end
  end

  def test_storage_yml_in_a_library_fails
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write_gemfiles(cwd, { "apps/orders" => EMPTY_GEMFILE })
      sync_projects_gemfile(cwd)
      write(cwd, "libs/domain/config/storage.yml", LOCAL_DISK)

      status, _out, err = check_result(cwd)

      assert_equal 1, status
      assert_includes err, LIBRARY_STORAGE
    end
  end

  private

  # A solution whose orders project declares storage.yml and the app.storage of each given environment.
  def storage_solution(cwd, storage_yml, production: nil, development: nil, gemfile: STORAGE_GEMFILE)
    write_solution(cwd)
    write_gemfiles(cwd, { "apps/orders" => gemfile })
    sync_projects_gemfile(cwd)
    write(cwd, STORAGE_PATH, storage_yml)
    write(cwd, "apps/orders/config/app.rb", storage_block(development)) if development
    write(cwd, "apps/orders/config/environments/production/app.rb", storage_block(production)) if production
  end

  def storage_block(name) = "Boto.configure do |app|\n  app.storage :#{name}\nend\n"
end
