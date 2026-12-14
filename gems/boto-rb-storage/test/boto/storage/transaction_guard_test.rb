# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "stringio"

class StorageTransactionGuardTest < Minitest::Test
  def setup
    @root = Dir.mktmpdir("storage-guard")
    @service = Boto::Storage::DiskService.new(name: "local", root: @root)
    @handle = Boto::Storage::Handle.new(@service, guard: Boto::Storage::TransactionGuard)
  end

  def teardown
    Fiber[Boto::Concurrency::TRANSACTION_KEY] = nil
    FileUtils.remove_entry(@root)
  end

  def test_outside_a_transaction_the_guard_passes
    Boto::Storage::TransactionGuard.check!
  end

  def test_inside_a_transaction_the_guard_raises
    Fiber[Boto::Concurrency::TRANSACTION_KEY] = :real

    assert_raises(Boto::Storage::TransactionError) { Boto::Storage::TransactionGuard.check! }
  end

  def test_inside_a_test_transaction_the_guard_passes
    Fiber[Boto::Concurrency::TRANSACTION_KEY] = Boto::Concurrency::TEST_TRANSACTION

    Boto::Storage::TransactionGuard.check!
  end

  def test_a_guarded_handle_writes_nothing_inside_a_transaction
    Fiber[Boto::Concurrency::TRANSACTION_KEY] = :real
    io = StringIO.new("hello")

    assert_raises(Boto::Storage::TransactionError) do
      @handle.put(io, filename: "a.txt", content_type: "text/plain")
    end
    assert_empty Dir.children(@root)
  end

  def test_a_guarded_handle_refuses_delete_inside_a_transaction
    attachment = @handle.put(StringIO.new("hello"), filename: "a.txt", content_type: "text/plain")
    Fiber[Boto::Concurrency::TRANSACTION_KEY] = :real

    assert_raises(Boto::Storage::TransactionError) { @handle.delete(attachment) }
    assert @service.exist?(attachment.key)
  end
end
