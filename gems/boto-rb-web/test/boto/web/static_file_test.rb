# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

class StaticFileTest < Minitest::Test
  CSS_TYPE = "text/css; charset=utf-8"

  def setup
    @dir = Dir.mktmpdir
    @path = File.join(@dir, "app.css")
    File.write(@path, "a{}")
    @stamp = Time.at(1)
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def test_serves_the_file_with_its_content_type
    status, headers, body = static_file.call({})

    assert_equal 200, status
    assert_equal CSS_TYPE, headers["content-type"]
    assert_equal ["a{}"], body
  end

  def test_without_reload_keeps_the_content_read_at_boot
    file = static_file

    rewrite("b{}", at: Time.at(2))

    assert_equal ["a{}"], file.call({}).last
  end

  def test_with_reload_serves_the_rewritten_file
    file = static_file(reload: true)

    rewrite("b{}", at: Time.at(2))

    assert_equal ["b{}"], file.call({}).last
  end

  def test_with_reload_an_unchanged_mtime_keeps_the_content
    file = static_file(reload: true)

    rewrite("b{}", at: Time.at(1))

    assert_equal ["a{}"], file.call({}).last
  end

  private

  # The stamp is the mtime the file reports: the test sets it, so no sleep is needed.
  def rewrite(content, at:)
    File.write(@path, content)
    @stamp = at
  end

  def static_file(reload: false)
    Boto::Web::StaticFile.new(path: @path, content_type: CSS_TYPE, reload:, mtime: ->(_path) { @stamp })
  end
end
