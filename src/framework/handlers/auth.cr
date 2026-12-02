require "kemal"

require "../controller"
require "./exceptions"

module Ktistec
  # Authentication middleware.
  #
  # Requires an authenticated session for every route not excluded
  # with `skip_auth`.
  #
  # Must run after every handler that rewrites the request's method
  # or path, so that the request that is authenticated is the request
  # that is routed.
  #
  class Auth < Kemal::Handler
    def call(env)
      return call_next(env) unless env.route_lookup.found?
      return call_next(env) if exclude_match?(env)
      # this gate exists to protect cookie-backed browser navigation.
      # bearer-token-derived sessions belong to API/MCP surfaces that
      # opt into `skip_auth` and authenticate per-route.
      return call_next(env) if env.session.account? && env.session.oauth_access_token_id.nil?

      # only apply on browser navigation
      if env.request.method == "GET" && env.accepts?("text/html")
        # include both the path and the query in the redirect path
        env.response.cookies["__Host-RedirectPath"] = HTTP::Cookie.new(
          name: "__Host-RedirectPath",
          value: URI.encode_path(env.request.resource),
          http_only: true,
          secure: true,
          samesite: HTTP::Cookie::SameSite::Lax,
          max_age: 5.minutes,
          path: "/",
        )
      end

      message = "Unauthorized"
      if env.accepts?("text/html")
        env.response.status_code = 401
        env.response.headers["Content-Type"] = "text/html"
        env.response.print render "src/views/pages/generic.html.slang", "src/views/layouts/default.html.ecr"
      else
        env.response.status_code = 401
        env.response.headers["Content-Type"] = "application/json"
        env.response.print %<{"msg":"#{message}"}>
      end
    end
  end

  use Auth.new
end
