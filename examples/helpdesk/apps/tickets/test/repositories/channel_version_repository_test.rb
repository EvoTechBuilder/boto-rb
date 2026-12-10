# frozen_string_literal: true

require "test_helper"

class Tickets::ChannelVersionRepositoryTest < Minitest::Test
  def test_a_new_channel_starts_at_zero_and_each_change_adds_one
    channel = "ticket:#{SecureRandom.hex(4)}"

    assert_equal 0, Tickets::ChannelVersionRepository.current(channel)
    assert_equal 1, Tickets::ChannelVersionRepository.next_version(channel)
    assert_equal 2, Tickets::ChannelVersionRepository.next_version(channel)
  end

  def test_channels_count_apart
    first = "queue-#{SecureRandom.hex(4)}"
    second = "queue-#{SecureRandom.hex(4)}"
    Tickets::ChannelVersionRepository.next_version(first)

    assert_equal 0, Tickets::ChannelVersionRepository.current(second)
  end
end
