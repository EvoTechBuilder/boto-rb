# frozen_string_literal: true

require "test_helper"

class S3RegistrationTest < Minitest::Test
  def test_s3_and_r2_are_registered_as_storage_services
    assert_equal Boto::Storage::S3::Service, Boto::Storage::Service.lookup("S3")
    assert_equal Boto::Storage::S3::R2Service, Boto::Storage::Service.lookup("R2")
  end
end
