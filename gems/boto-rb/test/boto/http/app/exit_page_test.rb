# frozen_string_literal: true

require "test_helper"

class Boto::App::ExitPageTest < Minitest::Test
  def test_answers_200_html_that_is_not_cached
    status, headers, _body = Boto::App::ExitPage.response("https://idp.example/logout")

    assert_equal 200, status
    assert_equal "text/html; charset=utf-8", headers["content-type"]
    assert_equal "no-store", headers["cache-control"]
  end

  def test_refreshes_to_the_url_and_links_to_it
    body = body_of("https://idp.example/logout")

    assert_includes body, %(<meta http-equiv="refresh" content="0; url=https://idp.example/logout">)
    assert_includes body, %(<a href="https://idp.example/logout">Continue</a>)
  end

  def test_escapes_quotes_angle_brackets_ampersands_and_apostrophes
    body = body_of(%(https://idp.example/x?a="1"&b='2'<script>))

    refute_includes body, %("1")
    refute_includes body, "<script>"
    assert_includes body, "a=&quot;1&quot;&amp;b=&#39;2&#39;&lt;script&gt;"
  end

  def test_gets_a_new_headers_hash_per_response
    _status, first, _body = Boto::App::ExitPage.response("https://idp.example")
    _status, second, _body = Boto::App::ExitPage.response("https://idp.example")

    refute_same first, second
  end

  private

  def body_of(url)
    _status, _headers, body = Boto::App::ExitPage.response(url)
    body.join
  end
end
