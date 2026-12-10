# frozen_string_literal: true

# Tests take the admin secret from the env that test/test_helper.rb passes to the boot; there are no overrides.
Boto::Plugin.configure do |plugin|
end
