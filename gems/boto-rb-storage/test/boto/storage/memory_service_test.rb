# frozen_string_literal: true

require "test_helper"
require_relative "../../support/service_contract"

class MemoryServiceTest < Minitest::Test
  include ServiceContract

  def build_service
    Boto::Storage::MemoryService.new(name: "memory")
  end

  def test_signed_url_is_a_memory_url
    assert_equal "memory://#{ServiceContract::KEY}", build_service.signed_url(ServiceContract::KEY, expires_in: 60)
  end

  def test_clear_forgets_every_file
    service = build_service
    write_body(service)

    service.clear

    refute service.exist?(ServiceContract::KEY)
  end

  private

  def write_body(service)
    service.write(ServiceContract::KEY, StringIO.new(ServiceContract::BODY), content_type: "text/plain", checksum: "x")
  end
end
