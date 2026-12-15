# frozen_string_literal: true

require "test_helper"
require "stringio"
require "uri"
require_relative "../../../../../boto-rb-storage/test/support/service_contract"

class S3ServiceTest < Minitest::Test
  include ServiceContract
  include StubS3

  BUCKET = "boto-test"

  def setup
    @files = {}
    @client = stub_client(@files)
  end

  def test_write_sends_the_type_and_the_checksum_without_its_prefix
    io = StringIO.new(BODY)
    checksum = Boto::Storage::Checksum.of(io)

    build_service.write(KEY, io, content_type: "text/plain", checksum:)

    params = put_params
    assert_equal BUCKET, params[:bucket]
    assert_equal KEY, params[:key]
    assert_equal "text/plain", params[:content_type]
    assert_equal checksum.delete_prefix("sha256-"), params[:checksum_sha256]
  end

  def test_write_does_not_prefix_the_key_again
    build_service(prefix: "app").write(KEY, StringIO.new(BODY), content_type: "text/plain", checksum: "sha256-x")

    assert_equal KEY, put_params[:key]
  end

  def test_signed_url_asks_for_the_type_and_an_attachment_disposition_by_default
    query = query_of(build_service.signed_url(KEY, **signing(disposition: :attachment, content_type: "image/png")))

    assert_equal "image/png", query["response-content-type"]
    assert_equal "attachment; filename*=UTF-8''foto.png", query["response-content-disposition"]
  end

  def test_signed_url_keeps_the_expiration_it_was_given
    query = query_of(build_service.signed_url(KEY, **signing(expires_in: 120)))

    assert_equal "120", query["X-Amz-Expires"]
  end

  def test_signed_url_is_inline_only_for_safe_types
    query = query_of(build_service.signed_url(KEY, **signing(disposition: :inline, content_type: "image/png")))

    assert_equal "inline; filename*=UTF-8''foto.png", query["response-content-disposition"]
  end

  def test_signed_url_sends_svg_as_an_attachment_even_when_inline_is_asked
    options = signing(disposition: :inline, content_type: "image/svg+xml", filename: "logo.svg")
    query = query_of(build_service.signed_url(KEY, **options))

    assert_equal "attachment; filename*=UTF-8''logo.svg", query["response-content-disposition"]
  end

  def test_signed_url_sends_html_as_an_attachment_even_when_inline_is_asked
    options = signing(disposition: :inline, content_type: "text/html", filename: "page.html")
    query = query_of(build_service.signed_url(KEY, **options))

    assert_equal "attachment; filename*=UTF-8''page.html", query["response-content-disposition"]
  end

  def test_healthy_when_the_bucket_answers
    assert_predicate build_service, :healthy?
  end

  def test_unhealthy_when_the_bucket_is_refused
    @client.stub_responses(:head_bucket, "NoSuchBucket")

    refute_predicate build_service, :healthy?
  end

  def test_unhealthy_when_the_network_is_down
    @client.stub_responses(:head_bucket, Seahorse::Client::NetworkingError.new(IOError.new("down")))

    refute_predicate build_service, :healthy?
  end

  def test_refuses_only_one_of_the_credential_keys
    error = assert_raises(ArgumentError) { build_service(access_key_id: "AKID") }

    assert_includes error.message, "s3"
  end

  def test_requires_a_bucket_and_a_region
    assert_raises(ArgumentError) { Boto::Storage::S3::Service.new(name: "s3", region: StubS3::REGION) }
    assert_raises(ArgumentError) { Boto::Storage::S3::Service.new(name: "s3", bucket: BUCKET) }
  end

  private

  def build_service(**)
    Boto::Storage::S3::Service.new(name: "s3", bucket: BUCKET, region: StubS3::REGION, client: @client, **)
  end

  def put_params
    @client.api_requests.find { |request| request[:operation_name] == :put_object }[:params]
  end

  def signing(expires_in: 300, disposition: :attachment, content_type: "image/png", filename: "foto.png")
    { expires_in:, disposition:, filename:, content_type: }
  end

  def query_of(url) = URI.decode_www_form(URI(url).query).to_h
end
