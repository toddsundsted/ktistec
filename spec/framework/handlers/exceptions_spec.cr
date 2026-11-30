require "../../../src/framework/handlers/exceptions"
require "../../../src/framework/controller"

require "../../spec_helper/controller"

class ExceptionsController
  include Ktistec::Controller

  skip_auth ["/exceptions/form"], POST
  skip_auth ["/exceptions/large"], GET

  post "/exceptions/form" do
  end

  get "/exceptions/large" do |env|
    env.response.print "x" * (IO::DEFAULT_BUFFER_SIZE * 2)
  end
end

class BrokenPipeIO < IO
  def read(slice : Bytes) : Int32
    raise NotImplementedError.new("read")
  end

  def write(slice : Bytes) : Nil
    raise IO::Error.from_os_error("write", Errno::EPIPE, target: self)
  end
end

Spectator.describe Ktistec::Exceptions do
  describe "malformed request body" do
    context "when the body is truncated" do
      let(headers) { HTTP::Headers{"Content-Type" => "multipart/form-data; boundary=1Aa"} }
      let(body) { %Q|--1Aa\r\nContent-Disposition: form-data; name="foo"\r\n\r\nbar| }

      it "returns 400" do
        post "/exceptions/form", headers, body
        expect(response.status_code).to eq(400)
      end

      it "does not log errors" do
        entries = capture_log("kemal") { post "/exceptions/form", headers, body }
        expect(entries.map(&.message)).to be_empty
      end
    end

    context "when the content type has no boundary" do
      let(headers) { HTTP::Headers{"Content-Type" => "multipart/form-data"} }

      it "returns 400" do
        post "/exceptions/form", headers, "whatever"
        expect(response.status_code).to eq(400)
      end

      it "does not log errors" do
        entries = capture_log("kemal") { post "/exceptions/form", headers, "whatever" }
        expect(entries.map(&.message)).to be_empty
      end
    end

    context "with JSON accepted" do
      let(headers) { HTTP::Headers{"Content-Type" => "multipart/form-data", "Accept" => "application/json"} }

      it "responds with an error" do
        post "/exceptions/form", headers, "whatever"
        expect(JSON.parse(response.body)["msg"]).to eq("bad request")
      end
    end

    context "with HTML accepted" do
      let(headers) { HTTP::Headers{"Content-Type" => "multipart/form-data", "Accept" => "text/html"} }

      it "responds with an error" do
        post "/exceptions/form", headers, "whatever"
        expect(XML.parse_html(response.body).xpath_nodes("/html//title").first).to match(/Bad Request/)
      end
    end
  end

  describe "client disconnect" do
    let(request) { HTTP::Request.new("GET", "/exceptions/large") }
    let(context) { HTTP::Server::Context.new(request, HTTP::Server::Response.new(BrokenPipeIO.new)) }

    it "writes to the disconnected client" do
      build_main_handler.call(context) rescue nil
      expect(context.response.closed?).to be_true
    end

    it "does not log errors" do
      entries = capture_log("kemal") { build_main_handler.call(context) rescue nil }
      expect(entries.map(&.message)).to be_empty
    end

    it "does not raise" do
      expect { build_main_handler.call(context) }.not_to raise_error
    end
  end
end
