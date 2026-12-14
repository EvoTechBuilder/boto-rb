# frozen_string_literal: true

require "test_helper"
require "uri"
require_relative "../../../../../boto-rb-storage/test/support/service_contract"

class R2ServiceTest < Minitest::Test
  include ServiceContract
  include StubS3

  ACCOUNT = "acc123"
  ENDPOINT_HOST = "acc123.r2.cloudflarestorage.com"

  def setup
    @files = {}
    @client = stub_client(@files)
  end

  # No client injected: the lazy one must derive the endpoint and the region from the options alone.
  def test_signs_for_the_account_endpoint_in_the_auto_region
    url = Boto::Storage::S3::R2Service.new(**r2_options).signed_url(KEY, **signing)

    assert_equal ENDPOINT_HOST, URI(url).host
    assert_equal "/boto-test/#{KEY}", URI(url).path
    assert_includes query_of(url)["X-Amz-Credential"], "/auto/s3/aws4_request"
  end

  def test_refuses_a_region
    assert_raises(ArgumentError) { build_service(r2_options.merge(region: "us-east-1")) }
  end

  def test_refuses_an_endpoint
    assert_raises(ArgumentError) { build_service(r2_options.merge(endpoint: "https://example.com")) }
  end

  def test_requires_the_credential_keys
    assert_raises(ArgumentError) { build_service(r2_options.except(:access_key_id)) }
  end

  def test_requires_the_account_id
    assert_raises(ArgumentError) { build_service(r2_options.except(:account_id)) }
  end

  private

  def build_service(options = r2_options)
    Boto::Storage::S3::R2Service.new(**options, client: @client)
  end

  def r2_options
    { name: "r2", bucket: "boto-test", account_id: ACCOUNT, access_key_id: StubS3::ACCESS_KEY,
      secret_access_key: StubS3::SECRET_KEY }
  end

  def signing
    { expires_in: 300, disposition: :attachment, filename: "foto.png", content_type: "image/png" }
  end

  def query_of(url) = URI.decode_www_form(URI(url).query).to_h
end
