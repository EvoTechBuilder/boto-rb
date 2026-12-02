# frozen_string_literal: true

require "socket"

# A loopback server that answers every request with the same body and keeps the request lines it got, so a test
# can see what a frontend (the Vite dev server) received.
class CannedServer
  attr_reader :requests

  def initialize(body: "", content_type: "text/plain", headers: [])
    @response = response_bytes(body, content_type, headers)
    @requests = []
    @server = TCPServer.new("127.0.0.1", 0)
    @thread = Thread.new { serve }
  end

  def url = "http://127.0.0.1:#{@server.addr[1]}"

  def close
    @server.close
    @thread.join
  end

  private

  def response_bytes(body, content_type, headers)
    head = ["HTTP/1.1 200 OK", "Content-Type: #{content_type}", "Content-Length: #{body.bytesize}", *headers,
            "Connection: close", "", ""]
    head.join("\r\n") + body
  end

  def serve
    loop { handle(@server.accept) }
  rescue IOError
    nil
  end

  def handle(client)
    method, target, = client.gets.split(" ")
    @requests << [method, target]
    client.read(request_length(client)) # the body is read too, so closing the socket does not reset the client
    client.write(@response)
  ensure
    client.close
  end

  # Reads the header lines up to the blank one and answers the Content-Length they declare (0 when there is none).
  def request_length(client)
    length = 0
    while (line = client.gets) && line != "\r\n"
      length = line.split(":", 2).last.to_i if line.downcase.start_with?("content-length:")
    end
    length
  end
end
