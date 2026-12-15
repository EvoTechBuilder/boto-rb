# frozen_string_literal: true

require "test_helper"
require "rack/mock"

# The browser of a request: what the view reads from it, and the commands an action queues for the browser.
class Boto::Web::BrowserTest < Minitest::Test
  Browser = Boto::Web::Browser

  def test_a_page_reads_its_path_query_and_first_language_from_the_request
    env = Rack::MockRequest.env_for("/products?page=2", "HTTP_ACCEPT_LANGUAGE" => "pt-BR,en;q=0.8")
    browser = Browser.for_page(env)

    assert_equal({ path: "/products", query: { "page" => "2" } }, browser.location)
    assert_equal "pt-BR", browser.language
    assert_nil browser.time_zone
  end

  def test_an_envelope_reads_the_location_language_and_time_zone_the_runtime_sent
    envelope = action("browser" => { "location" => "/cart?coupon=BLACK10", "language" => "en-US",
                                     "time_zone" => "America/Sao_Paulo" })
    browser = Browser.for_envelope(envelope, env_with_language("fr"))

    assert_equal({ path: "/cart", query: { "coupon" => "BLACK10" } }, browser.location)
    assert_equal "en-US", browser.language
    assert_equal "America/Sao_Paulo", browser.time_zone
  end

  def test_an_envelope_without_the_runtime_info_falls_back_to_the_header_and_no_location
    browser = Browser.for_envelope(action, env_with_language("fr"))

    assert_nil browser.location
    assert_equal "fr", browser.language
    assert_nil browser.time_zone
  end

  def test_a_location_that_is_not_a_path_of_the_page_is_no_location
    ["http://evil.test/x", "cart", 42, nil].each do |raw|
      browser = Browser.for_envelope(action("browser" => { "location" => raw }), {})

      assert_nil browser.location, raw.inspect
    end
  end

  def test_a_malformed_query_is_no_query
    browser = Browser.for_envelope(action("browser" => { "location" => "/cart?a=%zz" }), {})

    assert_equal({ path: "/cart", query: {} }, browser.location)
  end

  def test_an_action_queues_its_commands_in_order
    browser = Browser.for_envelope(action, {})

    browser.navigate("/orders/1")
    browser.replace("/orders")
    browser.back
    browser.copy("BLACK10")
    browser.focus("#coupon")
    browser.scroll_to(".total")

    assert_equal [["navigate", "/orders/1"], ["replace", "/orders"], ["back"], ["copy", "BLACK10"], ["focus", "#coupon"],
                  ["scroll_to", ".total"]], browser.commands
  end

  def test_navigate_and_replace_take_only_a_path_of_this_site
    browser = Browser.for_envelope(action, {})

    ["https://evil.test/", "//evil.test/", "/\\evil.test", "javascript:alert(1)", "relative", "/a\nb", "/a\tb",
     7].each do |path|
      assert_raises(ArgumentError, path.inspect) { browser.navigate(path) }
      assert_raises(ArgumentError, path.inspect) { browser.replace(path) }
    end
    assert_empty browser.commands
  end

  def test_a_path_with_a_query_and_a_fragment_is_a_path_of_this_site
    browser = Browser.for_envelope(action, {})

    browser.navigate("/search?q=caneca#resultados")

    assert_equal [["navigate", "/search?q=caneca#resultados"]], browser.commands
  end

  def test_copy_and_the_selectors_take_strings
    browser = Browser.for_envelope(action, {})

    assert_raises(ArgumentError) { browser.copy(nil) }
    assert_raises(ArgumentError) { browser.focus(:coupon) }
    assert_raises(ArgumentError) { browser.scroll_to(1) }
  end

  def test_a_page_mount_only_reads_the_browser
    browser = Browser.for_page(Rack::MockRequest.env_for("/"))

    error = assert_raises(ArgumentError) { browser.navigate("/x") }
    assert_includes error.message, "browser commands run in an action"
    assert_raises(ArgumentError) { browser.back }
  end

  def test_a_refresh_or_a_mount_envelope_only_reads_the_browser
    %w[refresh mount block].each do |kind|
      browser = Browser.for_envelope(action("kind" => kind), {})

      assert_raises(ArgumentError, kind) { browser.back }
    end
  end

  def test_a_browser_with_no_request_reads_nothing_and_queues_nothing
    assert_nil Browser::NONE.location
    assert_nil Browser::NONE.language
    assert_raises(ArgumentError) { Browser::NONE.back }
  end

  private

  def action(extra = {})
    { "v" => 1, "kind" => "action", "view" => "V", "path" => [], "changed" => {}, "action" => "go",
      "args" => {} }.merge(extra)
  end

  def env_with_language(language) = Rack::MockRequest.env_for("/", "HTTP_ACCEPT_LANGUAGE" => language)
end
