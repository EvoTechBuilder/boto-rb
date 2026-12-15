# frozen_string_literal: true

require "test_helper"

module ApiVersionNames
  class Show; end

  module V2
    class Show; end
  end

  module V10
    class Show; end
  end

  module Version
    class Show; end
  end

  module Products
    module V3
      class Show; end
    end
  end
end

class ApiVersionTest < Minitest::Test
  def name_of(klass) = Boto::ApiVersion.of(klass, ApiVersionNames)

  def test_of_returns_the_version_folder_of_the_endpoint
    assert_equal :v2, name_of(ApiVersionNames::V2::Show)
    assert_equal :v10, name_of(ApiVersionNames::V10::Show)
  end

  def test_of_is_nil_without_a_version_folder
    assert_nil name_of(ApiVersionNames::Show)
  end

  def test_of_ignores_a_module_that_only_looks_like_a_version
    assert_nil name_of(ApiVersionNames::Version::Show)
  end

  def test_of_only_reads_the_segment_right_after_the_namespace
    assert_nil name_of(ApiVersionNames::Products::V3::Show)
  end

  def test_build_reads_the_number_and_parses_the_sunset
    version = Boto::ApiVersion.build(:v10, deprecated: true, sunset: "2027-06-30")

    assert_equal [:v10, 10, true, Date.new(2027, 6, 30)],
                 [version.name, version.number, version.deprecated, version.sunset]
  end

  def test_build_without_declaration_is_current
    version = Boto::ApiVersion.build(:v2)

    assert_equal [false, nil], [version.deprecated, version.sunset]
    assert_nil version.deprecation_headers
  end

  def test_deprecation_headers_carry_the_sunset_in_http_date
    headers = Boto::ApiVersion.build(:v1, deprecated: true, sunset: "2027-06-30").deprecation_headers

    assert_equal({ "deprecation" => "true", "sunset" => "Wed, 30 Jun 2027 00:00:00 GMT" }, headers)
    assert_predicate headers, :frozen?
  end

  def test_deprecation_headers_without_sunset_only_have_deprecation
    assert_equal({ "deprecation" => "true" }, Boto::ApiVersion.build(:v1, deprecated: true).deprecation_headers)
  end

  def test_check_declaration_accepts_valid_names_and_options
    Boto::ApiVersion.check_declaration!(:v1, deprecated: false, sunset: nil)
    Boto::ApiVersion.check_declaration!("v12", deprecated: true, sunset: "2027-06-30")
  end

  def test_check_declaration_rejects_invalid_names
    ["V1", "v0", "v01", "version1", "v", nil, 1].each do |name|
      error = assert_raises(ArgumentError) { Boto::ApiVersion.check_declaration!(name, deprecated: false, sunset: nil) }
      assert_includes error.message, "invalid api version"
    end
  end

  def test_check_declaration_rejects_a_deprecated_that_is_not_boolean
    error = assert_raises(ArgumentError) { Boto::ApiVersion.check_declaration!(:v1, deprecated: "yes", sunset: nil) }

    assert_equal "api_version v1: deprecated must be true or false", error.message
  end

  def test_check_declaration_rejects_sunset_without_deprecated
    error = assert_raises(ArgumentError) { Boto::ApiVersion.check_declaration!(:v1, deprecated: false, sunset: "2027-06-30") }

    assert_equal "api_version v1: sunset needs deprecated: true", error.message
  end

  def test_check_declaration_rejects_a_sunset_that_is_not_iso_8601
    ["30/06/2027", "2027-02-30", 20_270_630, Date.new(2027, 6, 30)].each do |sunset|
      error = assert_raises(ArgumentError) { Boto::ApiVersion.check_declaration!(:v1, deprecated: true, sunset: sunset) }
      assert_includes error.message, "sunset must be an ISO 8601 date"
    end
  end
end
