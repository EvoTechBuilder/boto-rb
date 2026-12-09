# frozen_string_literal: true

module Boto
  module Web
    # The channels of a live stream and the frame of each message. A channel only the view listens to keeps the frame
    # it always had; a child's channel also names the paths it refreshes ([] is the view), so the browser refreshes
    # only those components.
    class LiveRoutes
      VIEW_PATH = [].freeze
      NO_CHILDREN = [].freeze
      Routes = Struct.new(:channels, :frame)

      # view_channels: the view's; children: the [path, channels] pairs of ChildChannels.
      def self.build(view_channels, children)
        owners = Hash.new { |hash, channel| hash[channel] = [] }
        view_channels.each { owners[_1] << VIEW_PATH }
        children.each { |path, channels| channels.each { owners[_1] << path } }
        frames = owners.to_h { |channel, paths| [channel, frame_for(channel, paths.uniq)] }
        Routes.new(frames.keys.freeze, ->(message) { frames.fetch(message.channel) })
      end

      def self.frame_for(channel, paths)
        return { channel: } if paths == [VIEW_PATH]

        { channel:, paths: }
      end
      private_class_method :frame_for
    end
  end
end
