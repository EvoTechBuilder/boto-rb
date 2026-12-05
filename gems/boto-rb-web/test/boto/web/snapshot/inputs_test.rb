# frozen_string_literal: true

require "test_helper"
require "support/templates/renderer_price"

class SnapshotInputsTest < Minitest::Test
  def test_dump_writes_each_input_as_its_type_dumps_it
    instance = RendererPrice.build(amount: BigDecimal("10.5"))

    assert_equal({ "amount" => "10.5" }, Boto::Web::Snapshot::Inputs.dump(instance))
  end
end
