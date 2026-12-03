# frozen_string_literal: true

# Development: a fixed token keeps boto run working without API_TOKENS.
Boto::Plugin.configure do |plugin|
  plugin.use :auth, tokens: %w[dev-token]
end
