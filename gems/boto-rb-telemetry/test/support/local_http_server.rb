# frozen_string_literal: true

require "socket"

# A plain HTTP/1.1 server on 127.0.0.1 that answers every request with 200 and keeps each request's headers, so a
# test can check what the client sent. It runs on its own thread, so the client can block on it.
class LocalHttpServer
  Request = Struct.new(:line, :headers)
  RESPONSE = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok"
  HEADER_SEPARATOR = ": "

  attr_reader :port, :requests

  def self.open
    server = new
    yield server
  ensure
    server&.close
  end

  def initialize
    @socket = TCPServer.new("127.0.0.1", 0)
    @port = @socket.addr[1]
    @requests = []
    @thread = Thread.new { serve }
  end

  def close
    @socket.close
    @thread.join
  end

  private

  def serve
    loop { answer(@socket.accept) }
  rescue IOError
    nil
  end

  def answer(client)
    @requests << read_request(client)
    client.write(RESPONSE)
  ensure
    client&.close
  end

  def read_request(client)
    line = client.gets.to_s.chomp
    headers = read_headers(client)
    client.read(headers["content-length"].to_i) # the body must go before the response, or the client sees a reset
    Request.new(line, headers)
  end

  def read_headers(client)
    headers = {}
    while (header = client.gets) && header != "\r\n"
      name, value = header.chomp.split(HEADER_SEPARATOR, 2)
      headers[name.downcase] = value
    end
    headers
  end
end
