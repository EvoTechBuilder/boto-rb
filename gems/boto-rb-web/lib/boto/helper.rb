# frozen_string_literal: true

module Boto
  # Extends a module of a project's src/helpers/. Its `client` marks a method that also runs in the browser.
  module Helper
    # Returns the name, so `client def money(value) = ...` reads as the declaration it is.
    def client(name)
      client_helper_names << name unless client_helper_names.include?(name)
      name
    end

    def client_helper_names = @client_helper_names ||= []
  end
end
