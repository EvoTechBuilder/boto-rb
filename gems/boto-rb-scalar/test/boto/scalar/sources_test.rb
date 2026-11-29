# frozen_string_literal: true

require "test_helper"

class ScalarSourcesTest < Minitest::Test
  DOCUMENTS = [
    { name: "v2", path: "/openapi/v2.json", deprecated: false },
    { name: "v1", path: "/openapi/v1.json", deprecated: true },
    { name: nil, path: "/openapi.json", deprecated: false }
  ].freeze

  def test_one_source_per_document_newest_first_and_the_complete_one_last
    assert_equal %w[v2 v1 all], sources.map { |source| source[:slug] }
  end

  def test_versions_are_titled_by_name_and_deprecated_ones_are_marked
    assert_equal ["v2", "v1 (deprecated)", "All versions"], sources.map { |source| source[:title] }
  end

  def test_only_the_newest_version_is_the_default
    assert_equal [true, false, false], sources.map { |source| source[:default] }
  end

  def test_each_source_points_at_its_document
    assert_equal ["/openapi/v2.json", "/openapi/v1.json", "/openapi.json"], sources.map { |source| source[:url] }
  end

  def test_urls_carry_the_mount_prefix
    urls = sources(prefix: "/catalogo").map { |source| source[:url] }

    assert_equal ["/catalogo/openapi/v2.json", "/catalogo/openapi/v1.json", "/catalogo/openapi.json"], urls
  end

  private

  def sources(prefix: "")
    Boto::Scalar::Sources.new(documents: DOCUMENTS, prefix: prefix).to_a
  end
end
