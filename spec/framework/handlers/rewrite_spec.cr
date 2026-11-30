require "../../../src/framework/handlers/rewrite"

require "../../spec_helper/controller"

class FooBarController
  include Ktistec::Controller

  skip_auth ["/actors/foobar"]

  get "/actors/foobar" do
    "gotcha"
  end
end

Spectator.describe Ktistec::Rewrite do
  it "runs after the exceptions handler" do
    handlers = Kemal::Config::CUSTOM_HANDLERS.map { |(_, handler)| handler.class }
    expect(handlers.index!(Ktistec::Rewrite)).to be > handlers.index!(Ktistec::Exceptions)
  end

  describe "get /@foobar" do
    it "rewrites the request" do
      get "/@foobar"
      expect(response.status_code).to eq(200)
      expect(response.body).to eq("gotcha")
    end
  end

  describe "get /%40foobar" do
    it "rewrites the request" do
      get "/%40foobar"
      expect(response.status_code).to eq(200)
      expect(response.body).to eq("gotcha")
    end
  end
end
