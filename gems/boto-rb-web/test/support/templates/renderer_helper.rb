# frozen_string_literal: true

# Fixture: a module of project helpers, handed to the renderer by argument.
module RendererShout
  def shout(text) = "#{text.upcase}!"
end

# Fixture: a project helper that is also a client helper, so the browser module carries it.
module RendererClientShout
  extend Boto::Helper

  client def shout(text) = "#{text}!"
end

# Fixture: a component whose template calls a project helper.
class RendererHelper < Boto::Component
  state :word, String, default: "oi"
end
