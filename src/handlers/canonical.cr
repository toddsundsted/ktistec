require "kemal"

require "../framework/handlers/exceptions"
require "../models/relationship/content/canonical"

module Ktistec::Handler
  # Canonical path mapping handler.
  #
  class Canonical < Kemal::Handler
    SUFFIXES = %w[thread]

    def call(env)
      return call_next(env) unless env.request.method.in?("GET", "HEAD")
      path = env.request.path
      suffix = SUFFIXES.find { |sfx| path.ends_with?("/#{sfx}") }
      if suffix
        segment = "/#{suffix}"
        path = path.chomp(segment)
      end
      if (canonical = Relationship::Content::Canonical.find?(to_iri: path)) && env.accepts?("text/html")
        env.response.headers.add("Cache-Control", "max-age=3600")
        env.redirect "#{canonical.from_iri}#{segment}", 301
      elsif (canonical = Relationship::Content::Canonical.find?(from_iri: path))
        env.request.path = "#{canonical.to_iri}#{segment}"
        env.invalidate_route_cache
        call_next(env)
      else
        call_next(env)
      end
    end
  end

  use Handler::Canonical.new
end
