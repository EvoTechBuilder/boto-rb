# frozen_string_literal: true

GEM_DIRS = %w[gems/boto-rb gems/boto-rb-telemetry gems/boto-rb-cli gems/boto-rb-security gems/boto-rb-web gems/boto-rb-ui
              gems/boto-rb-redis gems/boto-rb-swaggerui gems/boto-rb-data gems/boto-rb-jobs gems/boto-rb-gateway gems/boto-rb-management-ui gems/boto-rb-scalar gems/boto-rb-storage gems/boto-rb-storage-s3 gems/boto-rb-oauth2 gems/boto-rb-oidc].freeze

task default: :test

desc "Run RuboCop over the repository (not part of test)"
task :rubocop do
  sh "bundle exec rubocop"
end

desc "Run the test suite of every gem"
task :test do
  GEM_DIRS.each do |dir|
    Dir.chdir(File.join(__dir__, dir)) { sh "bundle exec rake test" }
  end
end
