# frozen_string_literal: true

# The pub/sub channel of a board: its card events, and the stream of GET /boards/:id/events subscribes to it.
class Tasks::Boards::Channel
  def self.for(board_id) = "board:#{board_id}"
end
