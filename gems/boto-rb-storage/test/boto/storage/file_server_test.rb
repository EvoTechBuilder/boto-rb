# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "rack/mock_request"
require "stringio"
require "tmpdir"
require "uri"
require_relative "../../support/fake_clock"

class FileServerTest < Minitest::Test
  SECRET = "x" * 64
  NOW = Time.at(1_800_000_000)
  NOTE = "hello storage"
  NAME = "relatório final.txt"
  KEY = "0190d2a4-1c3e-7b2a-9f00-123456789abc.txt"
  OTHER_KEY = "0190d2a4-1c3e-7b2a-9f00-000000000000.txt"
  PNG = "\x89PNG\r\n\x1a\n".b + ("0" * 16)
  SVG = '<svg xmlns="http://www.w3.org/2000/svg"></svg>'
  BIG = "0123456789abcdef" * 5000
  TAMPERS = { "expires" => "1800000999", "disposition" => "inline", "filename" => "other.txt",
              "content_type" => "text/html", "signature" => "A" * 43 }.freeze

  # Serves the bytes of a fixed string, with no path, so the app takes the streaming branch.
  class StreamService < Boto::Storage::Service
    def open(_key) = StringIO.new(BIG)
  end

  def setup
    @root = Dir.mktmpdir
    @clock = FakeClock.new(NOW)
    @signed = Boto::Storage::SignedUrl.new(secret: SECRET, project: "a", clock: @clock)
    @disk = Boto::Storage::DiskService.new(name: "disk", root: @root)
    @handle = Boto::Storage::Handle.new(@disk, url_signer: @signed)
    @server = build_server(signed: @signed, services: [@disk])
    @attachment = @handle.put(StringIO.new(NOTE), filename: NAME, content_type: "text/plain")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_serves_a_valid_url_with_the_security_headers
    response = get(@handle.url(@attachment))

    assert_equal 200, response.status
    assert_equal NOTE, response.body
    assert_equal "text/plain", response.headers["content-type"]
    assert_equal "nosniff", response.headers["x-content-type-options"]
    assert_equal "default-src 'none'; sandbox", response.headers["content-security-policy"]
    assert_equal "attachment; filename*=UTF-8''relat%C3%B3rio%20final.txt", response.headers["content-disposition"]
  end

  def test_url_is_valid_up_to_its_expiry_and_not_after
    url = @handle.url(@attachment)
    @clock.advance(300)
    assert_equal 200, get(url).status

    @clock.advance(1)
    assert_equal 404, get(url).status
  end

  def test_tampered_urls_are_not_found
    url = @handle.url(@attachment)

    tampered_urls(url).each do |label, bad_url|
      assert_equal 404, get(bad_url).status, label
    end
  end

  def test_url_of_another_project_is_not_found
    other = Boto::Storage::SignedUrl.new(secret: SECRET, project: "b", clock: @clock)
    server = build_server(signed: other, services: [@disk])

    assert_equal 404, get(@handle.url(@attachment), server:).status
  end

  def test_unknown_service_is_not_found
    assert_equal 404, get(sign(service_name: "ghost")).status
  end

  def test_invalid_key_is_not_found
    assert_equal 404, get(sign(key: "../secret.txt")).status
  end

  def test_signed_key_with_no_file_is_not_found
    assert_equal 404, get(sign(key: OTHER_KEY)).status
  end

  def test_post_is_not_found
    assert_equal 404, Rack::MockRequest.new(@server).post(@handle.url(@attachment)).status
  end

  def test_inline_is_kept_for_a_safe_type
    store(KEY, PNG, "image/png")

    response = get(sign(filename: "logo.png", content_type: "image/png", disposition: :inline))

    assert_equal 200, response.status
    assert_equal "inline; filename*=UTF-8''logo.png", response.headers["content-disposition"]
  end

  def test_inline_is_downgraded_to_attachment_for_svg_and_html
    store(OTHER_KEY, SVG, "image/svg+xml")

    ["image/svg+xml", "text/html"].each do |type|
      response = get(sign(filename: "page", content_type: type, disposition: :inline, key: OTHER_KEY))

      assert_equal 200, response.status, type
      assert_match(/\Aattachment;/, response.headers["content-disposition"], type)
    end
  end

  def test_range_returns_partial_content_on_a_disk_file
    response = get(@handle.url(@attachment), "HTTP_RANGE" => "bytes=0-3")

    assert_equal 206, response.status
    assert_equal "hell", response.body
  end

  def test_head_has_the_length_and_no_body
    response = Rack::MockRequest.new(@server).head(@handle.url(@attachment))

    assert_equal 200, response.status
    assert_equal NOTE.bytesize.to_s, response.headers["content-length"]
    assert_equal "", response.body
  end

  def test_script_name_is_in_front_of_the_generated_path
    url = @signed.generate(service_name: "disk", key: KEY, expires_in: 300, disposition: :attachment,
                           filename: "a.txt", content_type: "text/plain", script_name: "/painel")

    assert url.start_with?("/painel/_boto/storage/disk/")
  end

  def test_stream_without_a_path_is_served_in_blocks
    server = build_server(signed: @signed, services: [StreamService.new(name: "stream")])
    env = Rack::MockRequest.env_for(sign(service_name: "stream", filename: "big.bin",
                                         content_type: "application/octet-stream"))

    status, headers, body = server.call(env)
    chunks = []
    body.each { |chunk| chunks << chunk }
    body.close

    assert_equal 200, status
    assert_equal BIG.bytesize.to_s, headers["content-length"]
    assert_equal [65_536, 14_464], chunks.map(&:bytesize)
    assert_equal BIG, chunks.join
  end

  def test_verify_gives_nil_for_params_without_a_signature
    assert_nil @signed.verify(service_name: "disk", key: KEY, params: {})
  end

  private

  def build_server(signed:, services:)
    lookup = services.to_h { |service| [service.name, service] }
    Boto::Storage::FileServer.new(signed_url: signed, lookup: ->(name) { lookup[name] })
  end

  def get(url, server: @server, **env)
    Rack::MockRequest.new(server).get(url, env)
  end

  def sign(service_name: "disk", key: KEY, disposition: :attachment, filename: NAME, content_type: "text/plain")
    @signed.generate(service_name:, key:, expires_in: 300, disposition:, filename:, content_type:)
  end

  def store(key, bytes, content_type)
    @disk.write(key, StringIO.new(bytes), content_type:, checksum: "x")
  end

  def tampered_urls(url)
    uri = URI(url)
    query = Rack::Utils.parse_query(uri.query)
    variants = { "service" => url.sub("/disk/", "/memory/"), "key" => url.sub(@attachment.key, OTHER_KEY) }
    TAMPERS.each { |field, value| variants[field] = "#{uri.path}?#{URI.encode_www_form(query.merge(field => value))}" }
    variants
  end
end
