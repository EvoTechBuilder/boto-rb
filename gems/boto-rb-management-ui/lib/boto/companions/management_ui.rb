# frozen_string_literal: true

require "boto/management_ui"

Boto::CLI::Companion.define(:management_ui) do |companion|
  companion.port env: "BOTO_MANAGEMENT_PORT", default: 3900
  companion.app { |context| Boto::ManagementUi::App.new(context) }
end
