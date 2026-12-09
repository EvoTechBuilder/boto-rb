# frozen_string_literal: true

module Boto
  # Read-only credentials of one project. Keys are Symbols and the data is frozen, so a secret
  # cannot be changed after the boot. The messages name key paths, never values.
  class Credentials
    MISSING_MESSAGE = "credentials: missing %<project>s %<path>s"
    INSPECT_FORMAT = "#<Boto::Credentials %<project>s keys=%<keys>s>"
    MISSING = Object.new.freeze
    private_constant :MISSING

    def self.empty(project:) = Empty.new(project:)

    def self.missing_key(project:, message:) = WithoutKey.new(project:, message:)

    def initialize(hash, project:)
      @project = project
      @data = Tree.freeze_copy(hash)
    end

    def fetch(*path)
      value = lookup(path)
      raise KeyError, missing_message(path) if value.equal?(MISSING)

      value
    end

    def dig(*path)
      value = lookup(path)
      value.equal?(MISSING) ? nil : value
    end

    def [](key) = dig(key)

    def to_h
      check_readable!
      Tree.thaw(@data)
    end

    def empty?
      check_readable!
      @data.empty?
    end

    def inspect = format(INSPECT_FORMAT, project: @project, keys: @data.keys.inspect)

    alias to_s inspect

    private

    def lookup(path)
      check_readable!
      path.reduce(@data) do |node, key|
        symbol = key.to_s.to_sym
        return MISSING unless node.is_a?(Hash) && node.key?(symbol)

        node[symbol]
      end
    end

    def missing_message(path) = format(MISSING_MESSAGE, project: @project, path: path.join("."))

    def check_readable! = nil
  end
end
