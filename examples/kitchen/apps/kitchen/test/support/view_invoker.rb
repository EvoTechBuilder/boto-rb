# frozen_string_literal: true

# The invoker a view gets from a request, as a test double: it answers the endpoint calls with a
# fixed return or raises a fixed error, keeps the calls it got, and hands the view a browser
# that keeps the commands of an action.
class KitchenViewInvoker
  attr_reader :calls, :browser, :csrf_token

  def initialize(answer = nil, error: nil, csrf: nil)
    @answer = answer
    @error = error
    @csrf_token = csrf
    @calls = []
    @browser = Boto::Web::Browser.new(location: nil, language: nil, time_zone: nil, commands: true)
  end

  def call(klass, **params)
    @calls << [klass, params]
    raise @error if @error

    @answer
  end
end
