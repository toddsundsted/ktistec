require "kemal"

require "../controller"

module Ktistec
  # Exceptions handler.
  #
  # Handles exceptions that are not errors in the server, so they
  # never reach Kemal's exception handler (which logs them).
  #
  # A malformed request (a body or request line Kemal can't parse) is
  # the client's error: respond with 400.
  #
  # A client that closes its connection mid-response ends the request:
  # there is no one to respond to, and nothing to log.
  #
  # Must run before all other custom handlers.
  #
  class Exceptions < Kemal::Handler
    def call(env)
      call_next(env)
    rescue Kemal::Exceptions::BadRequest
      bad_request(env)
    rescue HTTP::Server::ClientError
      # the client is gone
    end

    private def bad_request(env)
      message = "Bad Request"
      env.response.status_code = 400
      if env.accepts?("text/html")
        env.response.headers["Content-Type"] = "text/html"
        env.response.print render "src/views/pages/generic.html.slang", "src/views/layouts/default.html.ecr"
      else
        env.response.headers["Content-Type"] = "application/json"
        env.response.print %<{"msg":"#{message.downcase}"}>
      end
    end
  end

  use Exceptions.new
end
