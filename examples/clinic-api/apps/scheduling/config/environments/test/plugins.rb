# frozen_string_literal: true

Boto::Plugin.configure do |plugin|
  # Tests take the admin secret from the env that test/test_helper.rb passes to the boot; there are no overrides.
end
