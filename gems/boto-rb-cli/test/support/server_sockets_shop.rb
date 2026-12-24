# frozen_string_literal: true

require "test_helper"

# The endpoints of the server socket tests: the server serves them the way `boto run` does.
module ServerSocketsShop
  extend Boto::ProjectApp::Namespace

  class Say < Boto::Schema
    field :text, String
  end

  # Echoes every message until the client closes; the protocol errors of the tests end this block.
  class Echo < Boto::Endpoint
    get "/echo"
    socket receives: { say: Say }, sends: { say: Say }

    def call
      connect do |socket|
        socket.each { |message| socket.emit :say, { text: message.data.text } }
      end
    end
  end

  class Gone < Boto::Endpoint
    get "/gone"
    socket receives: { say: Say }

    def call = not_found
  end

  # Sleeps longer than the io timeout before it reads: the client's messages wait in the kernel buffer meanwhile.
  class Slow < Boto::Endpoint
    get "/slow"
    socket receives: { say: Say }, sends: { say: Say }

    def call
      connect do |socket|
        sleep 1.5
        socket.each { |message| socket.emit :say, { text: message.data.text } }
      end
    end
  end

  # Asks for a new connection before it reads anything.
  class Leave < Boto::Endpoint
    get "/leave"
    socket receives: { say: Say }

    def call = connect { |socket| socket.close(reconnect: true) }
  end

  # Subscribes inside the block: the connection must close the subscription when the client goes.
  class Subscribing < Boto::Endpoint
    get "/subscribing"
    socket receives: { say: Say }, sends: { say: Say }

    def call
      connect do |socket|
        socket.each do |message|
          socket.relay(subscribe("late"))
          socket.emit :say, { text: message.data.text }
        end
      end
    end
  end

  # Revocation: publishing to the access channel closes the socket with 1001, so the client asks for it again.
  class Revoke < Boto::Endpoint
    get "/revoke"
    socket receives: { say: Say }, sends: { say: Say }

    def call
      room = subscribe("room")
      access = subscribe("access")
      connect(room, access) do |socket|
        socket.relay room
        Fiber.schedule { access.each { socket.close(reconnect: true) } }
        socket.each { |message| socket.emit :say, { text: message.data.text } }
      end
    end
  end

  class Hold < Boto::Endpoint
    get "/hold"
    socket receives: { say: Say }

    # Never reads and never ends: only the drain cut ends it.
    def call = connect { |_socket| sleep 5 }
  end

  # Writes until the client stops reading and the kernel buffers are full.
  class Flood < Boto::Endpoint
    get "/flood"
    socket receives: { say: Say }, sends: { say: Say }

    def call
      connect do |socket|
        loop do
          socket.emit :say, { text: "x" * 64_000 }
          sleep 0 # yields to the reactor, which a loop of writes that never waits would hog
        end
      end
    end
  end
end
