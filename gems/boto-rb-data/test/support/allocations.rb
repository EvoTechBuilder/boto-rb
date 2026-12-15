# frozen_string_literal: true

module AllocationHelper
  # Counts the objects allocated inside the block; GC stays off so a collection does not hide them.
  def allocations_during
    GC.disable
    before = GC.stat(:total_allocated_objects)
    yield
    GC.stat(:total_allocated_objects) - before
  ensure
    GC.enable
  end
end
