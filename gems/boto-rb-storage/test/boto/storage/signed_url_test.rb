# frozen_string_literal: true

require "test_helper"
require "uri"
require_relative "../../support/fake_clock"

class SignedUrlTest < Minitest::Test
  SECRET = "x" * 64
  PROJECT = "a"
  KEY = "docs/0190d2a4-1c3e-7b2a-9f00-123456789abc.txt"
  NOW = Time.at(1_800_000_000)
  OPTIONS = { expires_in: 300, disposition: :attachment, filename: "relatório.txt", content_type: "text/plain" }.freeze

  def setup
    @clock = FakeClock.new(NOW)
    @signer = build_signer
  end

  def test_generate_puts_the_script_name_and_the_service_and_key_in_the_path
    url = @signer.generate(service_name: "disk", key: KEY, script_name: "/painel", **OPTIONS)

    assert url.start_with?("/painel/_boto/storage/disk/#{KEY}?")
  end

  def test_expires_is_now_plus_expires_in
    assert_equal (NOW.to_i + 300).to_s, issue.fetch("expires")
  end

  def test_verify_returns_the_signed_disposition_filename_and_type
    assert_equal({ disposition: :attachment, filename: "relatório.txt", content_type: "text/plain" }, verify(issue))
  end

  def test_url_is_valid_up_to_its_expiry_and_not_after
    params = issue
    @clock.advance(300)
    refute_nil verify(params)

    @clock.advance(1)
    assert_nil verify(params)
  end

  def test_a_changed_field_fails_verification
    params = issue
    { "expires" => "1800000999", "disposition" => "inline", "filename" => "other.txt",
      "content_type" => "text/html", "signature" => "A" * 43 }.each do |field, value|
      assert_nil verify(params.merge(field => value)), field
    end
  end

  def test_a_changed_service_or_key_fails_verification
    params = issue

    assert_nil @signer.verify(service_name: "memory", key: KEY, params:)
    assert_nil @signer.verify(service_name: "disk", key: "docs/other.txt", params:)
  end

  def test_url_of_another_project_does_not_verify
    assert_nil build_signer(project: "b").verify(service_name: "disk", key: KEY, params: issue)
  end

  def test_url_signed_with_another_secret_does_not_verify
    assert_nil build_signer(secret: "y" * 64).verify(service_name: "disk", key: KEY, params: issue)
  end

  def test_missing_or_malformed_params_give_nil_without_raising
    params = issue

    assert_nil verify({})
    assert_nil verify(nil)
    assert_nil verify(params.merge("expires" => "soon"))
    assert_nil verify(params.reject { |name, _| name == "signature" })
    assert_nil verify(params.merge("expires" => ["1", "2"]))
  end

  def test_disposition_other_than_attachment_or_inline_fails_verification
    params = issue.merge("disposition" => "javascript")

    assert_nil verify(params)
  end

  def test_generate_refuses_an_unknown_disposition
    assert_raises(ArgumentError) { @signer.generate(service_name: "disk", key: KEY, **OPTIONS, disposition: :iframe) }
  end

  def test_call_is_generate_so_it_works_as_a_handle_url_signer
    assert_equal issue_url, @signer.call(service_name: "disk", key: KEY, **OPTIONS)
  end

  private

  def build_signer(secret: SECRET, project: PROJECT)
    Boto::Storage::SignedUrl.new(secret:, project:, clock: @clock)
  end

  def issue_url
    @signer.generate(service_name: "disk", key: KEY, **OPTIONS)
  end

  def issue
    Rack::Utils.parse_query(URI(issue_url).query)
  end

  def verify(params)
    @signer.verify(service_name: "disk", key: KEY, params:)
  end
end
