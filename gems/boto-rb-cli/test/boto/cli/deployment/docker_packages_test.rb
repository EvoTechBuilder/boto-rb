# frozen_string_literal: true

require "test_helper"

class Boto::CLI::DockerPackagesTest < Minitest::Test
  def test_build_stage_adds_the_driver_headers_to_build_essential
    assert_equal %w[build-essential libssl-dev libpq-dev], Boto::CLI::Deployment::DockerPackages.build(:postgres)
    assert_equal %w[build-essential libssl-dev default-libmysqlclient-dev],
                 Boto::CLI::Deployment::DockerPackages.build(:mysql)
    assert_equal %w[build-essential libssl-dev], Boto::CLI::Deployment::DockerPackages.build(:sqlite)
  end

  def test_runtime_stage_needs_libraries_only_for_postgres_and_mysql
    assert_equal %w[libpq5], Boto::CLI::Deployment::DockerPackages.runtime(:postgres)
    assert_equal %w[libmariadb3], Boto::CLI::Deployment::DockerPackages.runtime(:mysql)
    assert_empty Boto::CLI::Deployment::DockerPackages.runtime(:sqlite)
  end
end
