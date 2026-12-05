# frozen_string_literal: true

require "cgi"
require "json"
require_relative "request"

# The POST of the cart action. The envelope names the view by its snapshot, which the page carries in data-snapshot,
# so the request is built from a page fetched before the measurement starts.
module BenchWebAction
  class Error < StandardError; end

  ACTION = "add"
  ARGS = { "by" => 1 }.freeze
  ENVELOPE_VERSION = 1
  JSON_TYPE = "application/json"
  SNAPSHOT_PATTERN = /data-snapshot="([^"]+)"/

  def self.request(page, path:)
    body = JSON.generate(envelope(token(page)))
    BenchRequest.new(verb: "POST", path: path, headers: { BenchRequest::CONTENT_TYPE => JSON_TYPE }, body: body)
  end

  # The attribute is HTML-escaped (quotes become &quot;): the browser reads it back unescaped, so the envelope does too.
  def self.token(page)
    match = page.match(SNAPSHOT_PATTERN) or raise Error, "a página não traz data-snapshot"
    CGI.unescapeHTML(match[1])
  end

  def self.envelope(view)
    { "v" => ENVELOPE_VERSION, "kind" => "action", "view" => view, "path" => [], "changed" => {},
      "action" => ACTION, "args" => ARGS }
  end
end
