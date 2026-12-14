# frozen_string_literal: true

GEM_DIRS = %w[gems/boto-rb gems/boto-rb-telemetry gems/boto-rb-cli gems/boto-rb-security gems/boto-rb-web gems/boto-rb-redis gems/boto-rb-swaggerui gems/boto-rb-orm gems/boto-rb-data gems/boto-rb-gateway gems/boto-rb-management-ui gems/boto-rb-scalar gems/boto-rb-storage].freeze

task default: :test

desc "Run the test suite of every gem"
task :test do
  GEM_DIRS.each do |dir|
    Dir.chdir(File.join(__dir__, dir)) { sh "bundle exec rake test" }
  end
end
