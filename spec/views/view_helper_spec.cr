require "../../src/views/view_helper"

require "../spec_helper/controller"
require "../spec_helper/factory"

class FooBarController
  include Ktistec::Controller

  skip_auth [
    "/foo/bar/id_param/:id",
    "/foo/bar/iri_param/:id",
    "/foo/bar/provide",
    "/foo/bar/provide/turbo-stream",
  ]

  get "/foo/bar/id_param/:id" do |env|
    id_param(env).to_s
  end

  get "/foo/bar/iri_param/:id" do |env|
    iri_param(env, "/foo/bar").to_s
  end

  get "/foo/bar/provide" do |env|
    ok "views/provide", _basedir: "spec/spec_helper", env: env
  end

  get "/foo/bar/provide/turbo-stream" do |env|
    ok "views/provide", _basedir: "spec/spec_helper", _operation: "replace", _target: "foobar", env: env
  end
end

Spectator.describe FooBarController do
  describe "GET /foo/bar/id_param/:id" do
    it "is not successful for non-numeric parameters" do
      get "/foo/bar/id_param/five"
      expect(response.status_code).to eq(400)
    end

    it "is successful for numeric parameters" do
      get "/foo/bar/id_param/5"
      expect(response.status_code).to eq(200)
    end

    it "it returns the id of the resource" do
      get "/foo/bar/id_param/5"
      expect(response.body).to eq("5")
    end
  end

  describe "GET /foo/bar/iri_param/:id" do
    it "is not successful for invalid parameters" do
      get "/foo/bar/iri_param/+"
      expect(response.status_code).to eq(400)
    end

    it "is successful for valid parameters" do
      get "/foo/bar/iri_param/000"
      expect(response.status_code).to eq(200)
    end

    it "it returns the IRI of the resource" do
      get "/foo/bar/iri_param/000"
      expect(response.body).to eq("https://test.test/foo/bar/000")
    end
  end

  describe "provide" do
    let(html) { XML.parse_html(response.body) }

    context "given a page rendered with the layout" do
      before_each { get "/foo/bar/provide", HTTP::Headers{"Accept" => "text/html"} }

      it "renders the provided title" do
        expect(html.xpath_string("string(//title)")).to eq("#{Ktistec.settings.site} | Provided Title")
      end

      it "appends the provided head content in order" do
        expect(html.xpath_nodes("//head/meta[@data-provided]").map(&.["data-provided"])).to eq(["first", "second"])
      end
    end

    context "given a page rendered without the layout" do
      before_each { get "/foo/bar/provide/turbo-stream", HTTP::Headers{"Accept" => "text/vnd.turbo-stream.html"} }

      it "does not render the provided content" do
        expect(html.xpath_nodes("//meta[@data-provided]")).to be_empty
      end

      it "renders the page content" do
        expect(html.xpath_nodes("//p[@id='body']")).not_to be_empty
      end
    end
  end
end
