# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"

# The database layer lives in this gem but must not know the core or the Repository: a Boto constant that is not
# Boto::Orm would couple the layer to them.
class OrmLayerTest < Minitest::Test
  LIB_DIR = File.expand_path("../../../lib", __dir__)
  ORM_FILES = [File.join(LIB_DIR, "boto", "orm.rb"), *Dir[File.join(LIB_DIR, "boto", "orm", "**", "*.rb")]].freeze
  BOTO_CONSTANT = /\bBoto::([A-Z]\w*)/
  FULL_LINE_COMMENT = /\A\s*#/

  def test_orm_files_reference_no_boto_constant_outside_orm
    offenders = ORM_FILES.flat_map { |file| foreign_references(file) }

    assert_empty offenders, "Boto::Orm must not reference other Boto constants:\n#{offenders.join("\n")}"
  end

  private

  def foreign_references(file)
    File.readlines(file, chomp: true).each_with_index.filter_map do |line, index|
      next if line.match?(FULL_LINE_COMMENT)

      match = line.match(BOTO_CONSTANT)
      next if match.nil? || match[1] == "Orm"

      "#{file.delete_prefix("#{LIB_DIR}/")}:#{index + 1}: Boto::#{match[1]}"
    end
  end
end

# Runs in a fresh process: the test process already has the core loaded by other tests.
class OrmLoaderTest < Minitest::Test
  GEM_ROOT = File.expand_path("../../..", __dir__)

  def test_database_loader_resolves_the_orm_namespace
    code = 'require "boto/database"; p Boto::Orm.respond_to?(:connect)'

    output, status = Open3.capture2e(RbConfig.ruby, "-rbundler/setup", "-Ilib", "-e", code, chdir: GEM_ROOT)

    assert_predicate status, :success?, output
    assert_equal "true\n", output
  end
end
