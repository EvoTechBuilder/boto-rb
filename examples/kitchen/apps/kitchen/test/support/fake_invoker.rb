# frozen_string_literal: true

# Stands in for the request's endpoint invoker: answers each endpoint by its class, with a Hash, an error to raise, or
# a callable that receives the params. It keeps the calls, so a test can check what the component asked for.
class FakeInvoker
  NO_COOKIES = Boto::Web::RequestCookies::NONE

  attr_reader :calls
  attr_accessor :csrf_token

  def initialize(answers = {})
    @answers = answers
    @csrf_token = nil
    @calls = []
  end

  def call(klass, **params)
    @calls << [klass, params]
    answer = @answers.fetch(klass)
    raise answer if answer.is_a?(Exception)
    return answer.call(**params) if answer.respond_to?(:call)

    answer
  end

  def cookies = NO_COOKIES
end
