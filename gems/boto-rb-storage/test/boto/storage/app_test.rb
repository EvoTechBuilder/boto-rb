# frozen_string_literal: true

require "test_helper"
require "json"
require "support/storage_project"

# The upload path through a real App: the multipart body, the signed URL the app serves and the attachments.
class StorageAppTest < Minitest::Test
  include StorageProject

  def setup
    @dir = Dir.mktmpdir("storage-app")
    copy_project(@dir)
    @apps = []
  end

  def teardown
    @apps.each(&:stop)
    FileUtils.remove_entry(@dir)
  end

  def test_an_upload_is_served_back_by_the_app_at_its_signed_url
    app = track(start_app(plugin_for(@dir)))
    body = JSON.parse(upload(app).body)
    response = Rack::MockRequest.new(app).get(body.fetch("url"))

    assert_equal 200, response.status
    assert_equal png_bytes, response.body.b
  end

  def test_the_signed_url_carries_the_script_name_of_a_gateway_request
    app = track(start_app(plugin_for(@dir)))
    body = JSON.parse(upload(app, "SCRIPT_NAME" => "/painel").body)
    path = body.fetch("url").delete_prefix("/painel")
    response = Rack::MockRequest.new(app).get(path, "SCRIPT_NAME" => "/painel")

    assert body.fetch("url").start_with?("/painel/_boto/storage/local/"), body.fetch("url")
    assert_equal 200, response.status
  end

  def test_an_attachment_stays_with_the_service_that_wrote_it
    attachment = store_with(plugin_for(@dir, default: :local))
    later = started(plugin_for(@dir, default: :archive))

    assert_equal png_bytes, later.handle(attachment.service).read(attachment)
    assert_equal png_bytes, later.default.read(attachment)
  end

  def test_an_attachment_of_a_service_that_left_the_file_raises
    attachment = store_with(plugin_for(@dir))
    gone = attachment.with(service: "gone")
    plugin = plugin_for(@dir)
    plugin.start

    assert_raises(Boto::Storage::UnknownService) { plugin.default.read(gone) }
  end

  def test_put_refuses_to_run_inside_a_transaction
    plugin = started(plugin_for(@dir))

    with_fiber_mark(:real) do
      assert_raises(Boto::Storage::TransactionError) { plugin.default.put(File.open(PNG, "rb"), **put_options) }
    end
  end

  def test_put_runs_inside_a_test_transaction
    plugin = started(plugin_for(@dir))

    with_fiber_mark(Boto::Concurrency::TEST_TRANSACTION) do
      assert_equal "image/png", plugin.default.put(File.open(PNG, "rb"), **put_options).content_type
    end
  end

  private

  def track(app)
    @apps << app
    app
  end

  def started(plugin)
    plugin.attach(Struct.new(:title).new("StorageUploads"))
    plugin.start
    plugin
  end

  def store_with(plugin)
    app = track(start_app(plugin))
    JSON.parse(upload(app).body).fetch("attachment").then { Boto::Attachment.from_h(it) }
  end

  def put_options = { filename: "foto.png", content_type: "image/png" }

  def with_fiber_mark(mark)
    Fiber[Boto::Concurrency::TRANSACTION_KEY] = mark
    yield
  ensure
    Fiber[Boto::Concurrency::TRANSACTION_KEY] = nil
  end
end
