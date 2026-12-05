# frozen_string_literal: true

# One request that the load tools repeat: the same verb, path, headers and body on every hit.
class BenchRequest
  GET = "GET"
  CONTENT_TYPE = "Content-Type"

  attr_reader :verb, :path, :headers, :body

  def initialize(path:, verb: GET, headers: {}, body: nil)
    @path = path
    @verb = verb
    @headers = headers
    @body = body
  end

  def url(base) = "#{base}#{path}"

  def get? = verb == GET

  # Rack env keys: Content-Type has its own key, every other header becomes HTTP_*. The verb goes as env_for's method:.
  def rack_env
    headers.to_h { |name, value| [rack_key(name), value] }
  end

  private

  def rack_key(name)
    return "CONTENT_TYPE" if name == CONTENT_TYPE

    "HTTP_#{name.upcase.tr("-", "_")}"
  end
end
