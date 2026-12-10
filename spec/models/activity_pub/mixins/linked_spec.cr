require "../../../../src/models/activity_pub/mixins/linked"

require "../../../spec_helper/base"
require "../../../spec_helper/key_pair"
require "../../../spec_helper/network"

Spectator.describe Ktistec::Model::Linked do
  setup_spec

  class LinkedModel
    include Ktistec::Model
    include Ktistec::Model::Linked
    include Ktistec::Model::Deletable
    include Ktistec::Model::Undoable
    include ActivityPub

    @@table_name = "linked_models"

    @[Persistent]
    property linked_model_iri : String?

    @[Persistent]
    @[Excludable]
    property special : String?

    belongs_to linked_model, class_name: {{@type}}, foreign_key: linked_model_iri, primary_key: iri

    def to_json_ld(**options)
      JSON.build do |json|
        json.object do
          json.field "@id", iri
          json.field "@type", "LinkedModel"
          if (linked_model = self.linked_model?)
            json.field "https://www.w3.org/ns/activitystreams#linked" { json.raw linked_model.to_json_ld }
          elsif (linked_model_iri = self.linked_model_iri)
            json.field "https://www.w3.org/ns/activitystreams#linked", linked_model_iri
          end
        end
      end
    end

    def self.map(json, **options)
      json = Ktistec::JSON_LD.expand(JSON.parse(json)) if json.is_a?(String | IO)
      {
        "iri"              => json.dig?("@id").try(&.as_s),
        "_type"            => json.dig?("@type").try(&.as_s.split("#").last),
        "linked_model_iri" => json.dig?("https://www.w3.org/ns/activitystreams#linked").try(&.as_s?),
        "linked_model"     => if (linked_model = json.dig?("https://www.w3.org/ns/activitystreams#linked")) && linked_model.as_h?
          ActivityPub.from_json_ld(linked_model)
        end,
      }.compact
    end
  end

  before_each do
    Ktistec.database.exec <<-SQL
      CREATE TABLE IF NOT EXISTS linked_models (
        id integer PRIMARY KEY AUTOINCREMENT,
        iri varchar(255) NOT NULL,
        linked_model_iri text,
        special text,
        deleted_at datetime,
        undone_at datetime
      )
    SQL
  end
  after_each do
    Ktistec.database.exec "DROP TABLE IF EXISTS linked_models"
  end

  describe ".new" do
    it "includes Ktistec::Model::Linked" do
      expect(LinkedModel.new).to be_a(Ktistec::Model::Linked)
    end
  end

  describe "validation" do
    class BlankModel
      include Ktistec::Model
      include Ktistec::Model::Linked

      @@required_iri = false
    end

    it "may be absent" do
      expect(BlankModel.new.valid?).to be_true
    end

    before_each { LinkedModel.new(iri: "http://test.test/linked").save }

    it "must be present" do
      expect(LinkedModel.new.valid?).to be_false
    end

    it "must be an absolute URI" do
      expect(LinkedModel.new(iri: "/some_thing").valid?).to be_false
    end

    it "must be unique" do
      expect(LinkedModel.new(iri: "http://test.test/linked").valid?).to be_false
    end

    context "when the existing model is deleted" do
      before_each { LinkedModel.find("http://test.test/linked").delete! }

      it "must be unique" do
        expect(LinkedModel.new(iri: "http://test.test/linked").valid?).to be_false
      end
    end

    context "when the existing model is undone" do
      before_each { LinkedModel.find("http://test.test/linked").undo! }

      it "must be unique" do
        expect(LinkedModel.new(iri: "http://test.test/linked").valid?).to be_false
      end
    end

    context "when the existing model is special" do
      before_each { LinkedModel.find("http://test.test/linked").assign(special: "foobar").save }

      it "must be unique" do
        expect(LinkedModel.new(iri: "http://test.test/linked").valid?).to be_false
      end
    end

    it "is valid" do
      expect(LinkedModel.new(iri: "http://test.test/other").valid?).to be_true
    end
  end

  describe "the generated accessor" do
    let(subject) do
      LinkedModel.new(
        iri: "https://test.test/objects/subject",
        linked_model_iri: "https://remote/objects/object",
      )
    end
    let(object) do
      LinkedModel.new(
        iri: "https://remote/objects/object",
      )
    end
    let(key_pair) do
      KeyPair.new("https://key_pair")
    end

    it "does not fetch and does not return the object" do
      expect(subject.linked_model?(key_pair, dereference: false)).to be_nil
      expect(HTTP::Client.last?).to be_nil
    end

    it "fetches but does not return the object" do
      expect(subject.linked_model?(key_pair, dereference: true, ignore_cached: false)).to be_nil
      expect(HTTP::Client.last?).to match("GET #{object.iri}")
    end

    it "fetches but does not return the object" do
      expect(subject.linked_model?(key_pair, dereference: true, ignore_cached: true)).to be_nil
      expect(HTTP::Client.last?).to match("GET #{object.iri}")
    end

    context "when the response is an HTML page" do
      # a valid JSON-LD body served with an HTML content type -- proves
      # the guard skips on content type, not on unparseable bytes
      before_each do
        HTTP::Client.cache.set_response(
          object.iri,
          HTTP::Client::Response.new(200, headers: HTTP::Headers{"Content-Type" => "text/html"}, body: object.to_json_ld),
        )
      end

      it "fetches but does not parse or return the object" do
        expect(subject.linked_model?(key_pair, dereference: true)).to be_nil
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end
    end

    context "when linked object is local" do
      before_each do
        object.assign(iri: "https://test.test/objects/object").save
        subject.linked_model_iri = object.iri
      end

      it "returns but does not fetch the object" do
        expect(subject.linked_model?(key_pair, dereference: false)).not_to be_nil
        expect(HTTP::Client.last?).to be_nil
      end

      it "returns but does not fetch the object" do
        expect(subject.linked_model?(key_pair, dereference: true, ignore_cached: false)).not_to be_nil
        expect(HTTP::Client.last?).to be_nil
      end

      it "returns but does not fetch the object" do
        expect(subject.linked_model?(key_pair, dereference: true, ignore_cached: true)).not_to be_nil
        expect(HTTP::Client.last?).to be_nil
      end
    end

    context "when linked object is remote" do
      before_each do
        HTTP::Client.objects << object
        subject.linked_model_iri = object.iri
      end

      it "does not fetch and does not return the object" do
        expect(subject.linked_model?(key_pair, dereference: false)).to be_nil
        expect(HTTP::Client.last?).to be_nil
      end

      it "fetches and returns the object" do
        expect(subject.linked_model?(key_pair, dereference: true, ignore_cached: false)).not_to be_nil
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end

      it "fetches and returns the object" do
        expect(subject.linked_model?(key_pair, dereference: true, ignore_cached: true)).not_to be_nil
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end

      it "fetches and returns the object" do
        expect(subject.linked_model?(key_pair, dereference: true, include_deleted: false)).not_to be_nil
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end

      it "fetches and returns the object" do
        expect(subject.linked_model?(key_pair, dereference: true, include_deleted: true)).not_to be_nil
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end

      context "when object is cached" do
        before_each { object.save }

        it "returns but does not fetch the object" do
          expect(subject.linked_model?(key_pair, dereference: false)).not_to be_nil
          expect(HTTP::Client.last?).to be_nil
        end

        it "returns but does not fetch the object" do
          expect(subject.linked_model?(key_pair, dereference: true, ignore_cached: false)).not_to be_nil
          expect(HTTP::Client.last?).to be_nil
        end

        it "fetches and returns the object" do
          expect(subject.linked_model?(key_pair, dereference: true, ignore_cached: true)).not_to be_nil
          expect(HTTP::Client.last?).to match("GET #{object.iri}")
        end
      end
    end

    context "when linked object is cached and deleted" do
      before_each do
        HTTP::Client.objects << object
        object.save.delete!
        subject.linked_model_iri = object.iri
      end

      it "returns the object" do
        expect(subject.linked_model?(key_pair, dereference: false, include_deleted: true)).not_to be_nil
      end

      it "does not fetch the object" do
        subject.linked_model?(key_pair, dereference: true, include_deleted: true)
        expect(HTTP::Client.last?).to be_nil
      end
    end

    context "when linked object is cached and undone" do
      before_each do
        HTTP::Client.objects << object
        object.save.undo!
        subject.linked_model_iri = object.iri
      end

      it "returns the object" do
        expect(subject.linked_model?(key_pair, dereference: false, include_undone: true)).not_to be_nil
      end

      it "does not fetch the object" do
        subject.linked_model?(key_pair, dereference: true, include_undone: true)
        expect(HTTP::Client.last?).to be_nil
      end
    end

    context "when linked object is cached and unchanged" do
      before_each do
        HTTP::Client.objects << object
        subject.linked_model = object.save
      end

      pre_condition { expect(object.changed?).to be_false }

      it "returns but does not fetch the object" do
        expect(subject.linked_model?(key_pair, dereference: true, ignore_cached: false)).not_to be_nil
        expect(HTTP::Client.last?).to be_nil
      end

      it "fetches and returns the object" do
        expect(subject.linked_model?(key_pair, dereference: true, ignore_cached: true)).not_to be_nil
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end
    end

    context "when linked object is changed" do
      before_each do
        HTTP::Client.objects << object
        subject.linked_model = object
      end

      pre_condition { expect(object.changed?).to be_true }

      it "returns but does not fetch the object" do
        expect(subject.linked_model?(key_pair, dereference: true, ignore_changed: false)).not_to be_nil
        expect(HTTP::Client.last?).to be_nil
      end

      it "fetches and returns the object" do
        expect(subject.linked_model?(key_pair, dereference: true, ignore_changed: true)).not_to be_nil
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end
    end

    context "when linked object IRI does not match requested IRI" do
      let(requested_iri) { "https://remote/objects/requested" }

      before_each do
        HTTP::Client.objects[requested_iri] = object.to_json_ld
        subject.linked_model_iri = requested_iri
      end

      it "fetches the object" do
        subject.linked_model?(key_pair, dereference: true)
        expect(HTTP::Client.last?).to match("GET #{requested_iri}")
      end

      it "does not return the object" do
        result = subject.linked_model?(key_pair, dereference: true)
        expect(result).to be_nil
      end

      context "but the IRIs differ only by a trailing slash" do
        let(requested_iri) { "#{object.iri}/" }

        it "returns the object" do
          expect(subject.linked_model?(key_pair, dereference: true)).not_to be_nil
        end
      end
    end

    context "when the object is served after a redirect" do
      let(redirect_to) { "https://remote/objects/canonical" }

      before_each do
        HTTP::Client.cache.set_response(
          object.iri,
          HTTP::Client::Response.new(301, headers: HTTP::Headers{"Location" => redirect_to}),
        )
        HTTP::Client.objects[redirect_to] = object.to_json_ld
      end

      # a redirect within an origin is ordinary (canonicalization, a
      # CDN, etc.), and the origin's server is authoritative for its
      # own IRIs, so the check must not reject it.

      it "returns the object" do
        expect(subject.linked_model?(key_pair, dereference: true)).not_to be_nil
      end

      context "and the document claims the redirect target" do
        before_each do
          HTTP::Client.objects[redirect_to] = LinkedModel.new(iri: redirect_to).to_json_ld
        end

        it "returns the object" do
          expect(subject.linked_model?(key_pair, dereference: true)).not_to be_nil
        end
      end

      context "and the redirect crosses origins" do
        let(redirect_to) { "https://elsewhere/objects/canonical" }

        it "does not return the object" do
          expect(subject.linked_model?(key_pair, dereference: true)).to be_nil
        end
      end
    end

    context "when linked IRI contains a fragment" do
      let(iri) { "https://remote/objects/object#activity/like/12345" }

      before_each do
        subject.linked_model_iri = iri
      end

      it "does not fetch and does not return the object" do
        expect(subject.linked_model?(key_pair, dereference: true)).to be_nil
        expect(HTTP::Client.last?).to be_nil
      end

      it "does not fetch and does not return the object" do
        expect(subject.linked_model?(key_pair, dereference: true, ignore_cached: true)).to be_nil
        expect(HTTP::Client.last?).to be_nil
      end

      context "and linked object is cached" do
        before_each do
          subject.linked_model = object.assign(iri: iri).save
        end

        it "returns but does not fetch the object" do
          expect(subject.linked_model?(key_pair, dereference: true, ignore_cached: false)).not_to be_nil
          expect(HTTP::Client.last?).to be_nil
        end

        it "returns but does not fetch the object" do
          expect(subject.linked_model?(key_pair, dereference: true, ignore_cached: true)).not_to be_nil
          expect(HTTP::Client.last?).to be_nil
        end
      end
    end

    context "when linked IRI is based on the local host" do
      let(evil_iri) { "https://test.test.evil.com/objects/object" }

      before_each do
        subject.linked_model_iri = evil_iri
      end

      it "fetches the object" do
        subject.linked_model?(key_pair, dereference: true)
        expect(HTTP::Client.last?).to match("GET #{evil_iri}")
      end
    end

    context "given bad JSON" do
      before_each do
        HTTP::Client.objects[object.iri] = "<html>"
        subject.linked_model_iri = object.iri
      end

      it "does not raise an error" do
        expect { subject.linked_model?(key_pair, dereference: true) }.not_to raise_error
      end
    end

    context "given bad JSON-LD" do
      before_each do
        HTTP::Client.objects[object.iri] = "[]"
        subject.linked_model_iri = object.iri
      end

      it "does not raise an error" do
        expect { subject.linked_model?(key_pair, dereference: true) }.not_to raise_error
      end
    end

    context "given a bad JSON-LD value" do
      before_each do
        HTTP::Client.objects[object.iri] = %Q|{"@type":5}|
        subject.linked_model_iri = object.iri
      end

      it "does not raise an error" do
        expect { subject.linked_model?(key_pair, dereference: true) }.not_to raise_error
      end
    end

    context "given an unsupported type" do
      before_each do
        HTTP::Client.objects[object.iri] = %Q|{"as:linked":{"@type":"FooBarBaz"}}|
        subject.linked_model_iri = object.iri
      end

      it "does not raise an error" do
        expect { subject.linked_model?(key_pair, dereference: true) }.not_to raise_error
      end
    end

    context "given a document of another class" do
      before_each do
        HTTP::Client.objects[object.iri] = %Q|{"@id":"#{object.iri}","@type":"Note"}|
        subject.linked_model_iri = object.iri
      end

      it "does not raise an error" do
        expect { subject.linked_model?(key_pair, dereference: true) }.not_to raise_error
      end
    end

    context "when the deadline has passed" do
      it "does not fetch and does not return the object" do
        expect(subject.linked_model?(key_pair, dereference: true, deadline: Time.instant - 1.second)).to be_nil
        expect(HTTP::Client.last?).to be_nil
      end
    end
  end

  describe "the generated raising accessor" do
    let(subject) do
      LinkedModel.new(
        iri: "https://test.test/objects/subject",
        linked_model_iri: "https://remote/objects/object",
      )
    end
    let(object) do
      LinkedModel.new(
        iri: "https://remote/objects/object",
      )
    end
    let(key_pair) do
      KeyPair.new("https://key_pair")
    end

    context "when the response is an HTML page" do
      # a valid JSON-LD body served with an HTML content type -- proves
      # the guard skips on content type, not on unparseable bytes
      before_each do
        HTTP::Client.cache.set_response(
          object.iri,
          HTTP::Client::Response.new(200, headers: HTTP::Headers{"Content-Type" => "text/html"}, body: object.to_json_ld),
        )
      end

      it "fetches the object and raises an error" do
        expect { subject.linked_model(key_pair, dereference: true, deadline: nil) }.to raise_error(Ktistec::Network::TransientError)
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end
    end

    context "when linked object is local" do
      before_each do
        object.assign(iri: "https://test.test/objects/object").save
        subject.linked_model_iri = object.iri
      end

      it "returns but does not fetch the object" do
        expect(subject.linked_model(key_pair, dereference: true, deadline: nil)).not_to be_nil
        expect(HTTP::Client.last?).to be_nil
      end
    end

    context "when linked object is remote" do
      before_each { HTTP::Client.objects << object }

      it "returns and fetches the object" do
        expect(subject.linked_model(key_pair, dereference: true, deadline: nil)).not_to be_nil
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end
    end

    context "when there is no foreign key" do
      before_each { subject.linked_model_iri = nil }

      it "does not fetch and raises an error" do
        expect { subject.linked_model(key_pair, dereference: true, deadline: nil) }.to raise_error(Ktistec::Model::NotFound)
        expect(HTTP::Client.last?).to be_nil
      end
    end

    context "when dereference is false and the object is not cached" do
      it "does not fetch the object and raises an error" do
        expect { subject.linked_model(key_pair, dereference: false, deadline: nil) }.to raise_error(Ktistec::Model::NotFound)
        expect(HTTP::Client.last?).to be_nil
      end
    end

    context "when the remote returns an error status" do
      it "fetches the object and raises an error" do
        expect { subject.linked_model(key_pair, dereference: true, deadline: nil) }.to raise_error(Ktistec::Network::NotFoundError)
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end
    end

    context "when the remote is unreachable" do
      before_each { subject.linked_model_iri = "https://remote/timeout-error" }

      it "fetches the object and raises an error" do
        expect { subject.linked_model(key_pair, dereference: true, deadline: nil) }.to raise_error(Ktistec::Network::TransientError)
        expect(HTTP::Client.last?).to match("GET https://remote/timeout-error")
      end
    end

    context "when the deadline has passed" do
      it "does not fetch the object and raises an error" do
        expect { subject.linked_model(key_pair, dereference: true, deadline: Time.instant - 1.second) }.to raise_error(Ktistec::Network::TransientError)
        expect(HTTP::Client.last?).to be_nil
      end
    end

    context "when linked object IRI does not match requested IRI" do
      let(requested_iri) { "https://remote/objects/requested" }

      before_each do
        HTTP::Client.objects[requested_iri] = object.to_json_ld
        subject.linked_model_iri = requested_iri
      end

      it "fetches the object and raises an error" do
        expect { subject.linked_model(key_pair, dereference: true, deadline: nil) }.to raise_error(Ktistec::JSON_LD::MismatchedIRI)
        expect(HTTP::Client.last?).to match("GET #{requested_iri}")
      end

      context "but the IRIs differ only by a trailing slash" do
        let(requested_iri) { "#{object.iri}/" }

        it "returns the object" do
          expect(subject.linked_model(key_pair, dereference: true, deadline: nil)).not_to be_nil
        end
      end
    end

    context "when linked IRI contains a fragment" do
      let(iri) { "https://remote/objects/object#activity/like/12345" }

      before_each { subject.linked_model_iri = iri }

      it "does not fetch the object and raises an error" do
        expect { subject.linked_model(key_pair, dereference: true, deadline: nil) }.to raise_error(Ktistec::Model::Linked::FragmentIRI)
        expect(HTTP::Client.last?).to be_nil
      end

      context "and linked object is cached" do
        before_each { subject.linked_model = object.assign(iri: iri).save }

        it "returns but does not fetch the object" do
          expect(subject.linked_model(key_pair, dereference: true, deadline: nil)).not_to be_nil
          expect(HTTP::Client.last?).to be_nil
        end
      end
    end

    context "when linked object is cached and unchanged" do
      before_each do
        HTTP::Client.objects << object
        subject.linked_model = object.save
      end

      pre_condition { expect(object.changed?).to be_false }

      it "returns but does not fetch the object" do
        expect(subject.linked_model(key_pair, dereference: true, ignore_cached: false, deadline: nil)).not_to be_nil
        expect(HTTP::Client.last?).to be_nil
      end

      it "fetches and returns the object" do
        expect(subject.linked_model(key_pair, dereference: true, ignore_cached: true, deadline: nil)).not_to be_nil
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end

      context "and the forced fetch fails" do
        before_each { HTTP::Client.cache.delete(object.iri) }

        it "raises an error" do
          expect { subject.linked_model(key_pair, dereference: true, ignore_cached: true, deadline: nil) }.to raise_error(Ktistec::Network::NotFoundError)
        end
      end
    end

    context "when linked object is cached and the remote returns a mismatched document" do
      before_each do
        subject.linked_model = object.save
        HTTP::Client.objects[object.iri] = LinkedModel.new(iri: "https://remote/objects/other").to_json_ld
      end

      it "raises an error" do
        expect { subject.linked_model(key_pair, dereference: true, ignore_cached: true, deadline: nil) }.to raise_error(Ktistec::JSON_LD::MismatchedIRI)
      end
    end

    context "when linked object is changed" do
      before_each do
        HTTP::Client.objects << object
        subject.linked_model = object
      end

      pre_condition { expect(object.changed?).to be_true }

      it "returns but does not fetch the object" do
        expect(subject.linked_model(key_pair, dereference: true, ignore_changed: false, deadline: nil)).not_to be_nil
        expect(HTTP::Client.last?).to be_nil
      end

      it "fetches and returns the object" do
        expect(subject.linked_model(key_pair, dereference: true, ignore_changed: true, deadline: nil)).not_to be_nil
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end

      context "and a forced refresh fails" do
        before_each { HTTP::Client.cache.delete(object.iri) }

        it "raises an error" do
          expect { subject.linked_model(key_pair, dereference: true, ignore_changed: true, deadline: nil) }.to raise_error(Ktistec::Network::NotFoundError)
        end
      end
    end

    context "given bad JSON" do
      before_each do
        HTTP::Client.objects[object.iri] = "<html>"
        subject.linked_model_iri = object.iri
      end

      it "raises an error" do
        expect { subject.linked_model(key_pair, dereference: true, deadline: nil) }.to raise_error(JSON::ParseException)
      end
    end

    context "given bad JSON-LD" do
      before_each do
        HTTP::Client.objects[object.iri] = "[]"
        subject.linked_model_iri = object.iri
      end

      it "raises an error" do
        expect { subject.linked_model(key_pair, dereference: true, deadline: nil) }.to raise_error(Ktistec::JSON_LD::Error)
      end
    end

    context "given a bad JSON-LD value" do
      before_each do
        HTTP::Client.objects[object.iri] = %Q|{"@type":5}|
        subject.linked_model_iri = object.iri
      end

      it "raises an error" do
        expect { subject.linked_model(key_pair, dereference: true, deadline: nil) }.to raise_error(Ktistec::JSON_LD::Error)
      end
    end

    context "given an unsupported type" do
      before_each do
        HTTP::Client.objects[object.iri] = %Q|{"as:linked":{"@type":"FooBarBaz"}}|
        subject.linked_model_iri = object.iri
      end

      it "raises an error" do
        expect { subject.linked_model(key_pair, dereference: true, deadline: nil) }.to raise_error(NotImplementedError)
      end
    end

    context "given a document of another class" do
      before_each do
        HTTP::Client.objects[object.iri] = %Q|{"@id":"#{object.iri}","@type":"Note"}|
        subject.linked_model_iri = object.iri
      end

      it "raises an error" do
        expect { subject.linked_model(key_pair, dereference: true, deadline: nil) }.to raise_error(Ktistec::JSON_LD::Error)
      end
    end
  end

  describe ".dereference?" do
    let(subject) do
      LinkedModel
    end
    let(object) do
      LinkedModel.new(
        iri: "https://remote/objects/object",
      )
    end
    let(key_pair) do
      KeyPair.new("https://key_pair")
    end

    it "fetches but does not return the object" do
      expect(subject.dereference?(key_pair, object.iri, ignore_cached: false)).to be_nil
      expect(HTTP::Client.last?).to match("GET #{object.iri}")
    end

    it "fetches but does not return the object" do
      expect(subject.dereference?(key_pair, object.iri, ignore_cached: true)).to be_nil
      expect(HTTP::Client.last?).to match("GET #{object.iri}")
    end

    context "when the response is an HTML page" do
      # a valid JSON-LD body served with an HTML content type -- proves
      # the guard skips on content type, not on unparseable bytes
      before_each do
        HTTP::Client.cache.set_response(
          object.iri,
          HTTP::Client::Response.new(200, headers: HTTP::Headers{"Content-Type" => "text/html"}, body: object.to_json_ld),
        )
      end

      it "fetches but does not parse or return the object" do
        expect(subject.dereference?(key_pair, object.iri)).to be_nil
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end
    end

    context "when linked IRI is based on the local host" do
      let(crafted_iri) { "https://test.test.evil.com/objects/object" }

      it "fetches the object" do
        subject.dereference?(key_pair, crafted_iri)
        expect(HTTP::Client.last?).to match("GET #{crafted_iri}")
      end
    end

    context "when linked object is local" do
      before_each { object.assign(iri: "https://test.test/objects/object").save }

      it "returns but does not fetch the object" do
        expect(subject.dereference?(key_pair, object.iri, ignore_cached: false)).not_to be_nil
        expect(HTTP::Client.last?).to be_nil
      end

      it "returns but does not fetch the object" do
        expect(subject.dereference?(key_pair, object.iri, ignore_cached: true)).not_to be_nil
        expect(HTTP::Client.last?).to be_nil
      end

      context "when object is deleted" do
        before_each { object.delete! }

        it "does not return and does not fetch the object" do
          expect(subject.dereference?(key_pair, object.iri, include_deleted: false)).to be_nil
          expect(HTTP::Client.last?).to be_nil
        end

        it "returns but does not fetch the object" do
          expect(subject.dereference?(key_pair, object.iri, include_deleted: true)).not_to be_nil
          expect(HTTP::Client.last?).to be_nil
        end
      end

      context "when object is undone" do
        before_each { object.undo! }

        it "does not return and does not fetch the object" do
          expect(subject.dereference?(key_pair, object.iri, include_undone: false)).to be_nil
          expect(HTTP::Client.last?).to be_nil
        end

        it "returns but does not fetch the object" do
          expect(subject.dereference?(key_pair, object.iri, include_undone: true)).not_to be_nil
          expect(HTTP::Client.last?).to be_nil
        end
      end
    end

    context "when linked object is remote" do
      before_each { HTTP::Client.objects << object }

      it "fetches and returns the object" do
        expect(subject.dereference?(key_pair, object.iri, ignore_cached: false)).not_to be_nil
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end

      it "fetches and returns the object" do
        expect(subject.dereference?(key_pair, object.iri, ignore_cached: true)).not_to be_nil
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end

      context "when object is cached" do
        before_each { object.save }

        it "returns but does not fetch the object" do
          expect(subject.dereference?(key_pair, object.iri, ignore_cached: false)).not_to be_nil
          expect(HTTP::Client.last?).to be_nil
        end

        it "fetches and returns the object" do
          expect(subject.dereference?(key_pair, object.iri, ignore_cached: true)).not_to be_nil
          expect(HTTP::Client.last?).to match("GET #{object.iri}")
        end

        context "when object is deleted" do
          before_each { object.delete! }

          it "fetches and returns the object" do
            expect(subject.dereference?(key_pair, object.iri, include_deleted: false)).not_to be_nil
            expect(HTTP::Client.last?).to match("GET #{object.iri}")
          end

          it "returns but does not fetch the object" do
            expect(subject.dereference?(key_pair, object.iri, include_deleted: true)).not_to be_nil
            expect(HTTP::Client.last?).to be_nil
          end
        end
      end
    end

    context "when linked object IRI does not match requested IRI" do
      let(requested_iri) { "https://remote/objects/requested" }

      before_each do
        HTTP::Client.objects[requested_iri] = object.to_json_ld
      end

      it "fetches the object" do
        subject.dereference?(key_pair, requested_iri)
        expect(HTTP::Client.last?).to match("GET #{requested_iri}")
      end

      it "does not return the object" do
        result = subject.dereference?(key_pair, requested_iri)
        expect(result).to be_nil
      end

      context "but the IRIs differ only by a trailing slash" do
        let(requested_iri) { "#{object.iri}/" }

        it "returns the object" do
          expect(subject.dereference?(key_pair, requested_iri)).not_to be_nil
        end
      end
    end

    context "when the object is served after a redirect" do
      let(redirect_to) { "https://remote/objects/canonical" }

      before_each do
        HTTP::Client.cache.set_response(
          object.iri,
          HTTP::Client::Response.new(301, headers: HTTP::Headers{"Location" => redirect_to}),
        )
        HTTP::Client.objects[redirect_to] = object.to_json_ld
      end

      # a redirect within an origin is ordinary (canonicalization, a
      # CDN, etc.), and the origin's server is authoritative for its
      # own IRIs, so the check must not reject it.

      it "returns the object" do
        expect(subject.dereference?(key_pair, object.iri)).not_to be_nil
      end

      context "and the document claims the redirect target" do
        before_each do
          HTTP::Client.objects[redirect_to] = LinkedModel.new(iri: redirect_to).to_json_ld
        end

        it "returns the object" do
          expect(subject.dereference?(key_pair, object.iri)).not_to be_nil
        end
      end

      context "and the redirect crosses origins" do
        let(redirect_to) { "https://elsewhere/objects/canonical" }

        it "does not return the object" do
          expect(subject.dereference?(key_pair, object.iri)).to be_nil
        end
      end
    end

    context "when IRI contains a fragment" do
      let(iri) { "https://remote/objects/object#updates/123456" }

      it "does not return and does not fetch the object" do
        expect(subject.dereference?(key_pair, iri)).to be_nil
        expect(HTTP::Client.last?).to be_nil
      end

      it "does not return and does not fetch the object" do
        expect(subject.dereference?(key_pair, iri, ignore_cached: true)).to be_nil
        expect(HTTP::Client.last?).to be_nil
      end

      context "and object is cached" do
        before_each do
          object.assign(iri: iri).save
        end

        it "returns but does not fetch the object" do
          expect(subject.dereference?(key_pair, iri, ignore_cached: false)).not_to be_nil
          expect(HTTP::Client.last?).to be_nil
        end

        it "does not return and does not fetch the object" do
          expect(subject.dereference?(key_pair, iri, ignore_cached: true)).to be_nil
          expect(HTTP::Client.last?).to be_nil
        end
      end
    end

    context "given bad JSON" do
      before_each do
        HTTP::Client.objects[object.iri] = "<html>"
      end

      it "does not raise an error" do
        expect { subject.dereference?(key_pair, object.iri) }.not_to raise_error
      end
    end

    context "given bad JSON-LD" do
      before_each do
        HTTP::Client.objects[object.iri] = "[]"
      end

      it "does not raise an error" do
        expect { subject.dereference?(key_pair, object.iri) }.not_to raise_error
      end
    end

    context "given a bad JSON-LD value" do
      before_each do
        HTTP::Client.objects[object.iri] = %Q|{"@type":5}|
      end

      it "does not raise an error" do
        expect { subject.dereference?(key_pair, object.iri) }.not_to raise_error
      end
    end

    context "given an unsupported type" do
      before_each do
        HTTP::Client.objects[object.iri] = %Q|{"as:linked":{"@type":"FooBarBaz"}}|
      end

      it "does not raise an error" do
        expect { subject.dereference?(key_pair, object.iri) }.not_to raise_error
      end
    end

    context "when the deadline has passed" do
      it "does not fetch and does not return the object" do
        expect(subject.dereference?(key_pair, object.iri, deadline: Time.instant - 1.second)).to be_nil
        expect(HTTP::Client.last?).to be_nil
      end
    end
  end

  describe ".dereference" do
    let(subject) do
      LinkedModel
    end
    let(object) do
      LinkedModel.new(
        iri: "https://remote/objects/object",
      )
    end
    let(key_pair) do
      KeyPair.new("https://key_pair")
    end

    context "when the response is an HTML page" do
      # a valid JSON-LD body served with an HTML content type -- proves
      # the guard skips on content type, not on unparseable bytes
      before_each do
        HTTP::Client.cache.set_response(
          object.iri,
          HTTP::Client::Response.new(200, headers: HTTP::Headers{"Content-Type" => "text/html"}, body: object.to_json_ld),
        )
      end

      it "fetches the object and raises an error" do
        expect { subject.dereference(key_pair, object.iri, deadline: nil) }.to raise_error(Ktistec::Network::TransientError)
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end
    end

    context "when linked object is local" do
      before_each { object.assign(iri: "https://test.test/objects/object").save }

      it "returns but does not fetch the object" do
        expect(subject.dereference(key_pair, object.iri, deadline: nil)).not_to be_nil
        expect(HTTP::Client.last?).to be_nil
      end

      context "when object is deleted" do
        before_each { object.delete! }

        it "does not fetch the object and raises an error" do
          expect { subject.dereference(key_pair, object.iri, include_deleted: false, deadline: nil) }.to raise_error(Ktistec::Model::NotFound)
          expect(HTTP::Client.last?).to be_nil
        end

        it "returns but does not fetch the object" do
          expect(subject.dereference(key_pair, object.iri, include_deleted: true, deadline: nil)).not_to be_nil
          expect(HTTP::Client.last?).to be_nil
        end
      end

      context "when object is undone" do
        before_each { object.undo! }

        it "does not fetch the object and raises an error" do
          expect { subject.dereference(key_pair, object.iri, include_undone: false, deadline: nil) }.to raise_error(Ktistec::Model::NotFound)
          expect(HTTP::Client.last?).to be_nil
        end

        it "returns but does not fetch the object" do
          expect(subject.dereference(key_pair, object.iri, include_undone: true, deadline: nil)).not_to be_nil
          expect(HTTP::Client.last?).to be_nil
        end
      end
    end

    context "when linked object is remote" do
      before_each { HTTP::Client.objects << object }

      it "returns and fetches the object" do
        expect(subject.dereference(key_pair, object.iri, deadline: nil)).not_to be_nil
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end

      context "when object is cached" do
        before_each { object.save }

        it "returns but does not fetch the object" do
          expect(subject.dereference(key_pair, object.iri, ignore_cached: false, deadline: nil)).not_to be_nil
          expect(HTTP::Client.last?).to be_nil
        end

        it "fetches and returns the object" do
          expect(subject.dereference(key_pair, object.iri, ignore_cached: true, deadline: nil)).not_to be_nil
          expect(HTTP::Client.last?).to match("GET #{object.iri}")
        end
      end
    end

    context "when a local object does not exist" do
      let(missing_iri) { "https://test.test/objects/missing" }

      it "does not fetch and raises an error" do
        expect { subject.dereference(key_pair, missing_iri, deadline: nil) }.to raise_error(Ktistec::Model::NotFound)
        expect(HTTP::Client.last?).to be_nil
      end
    end

    context "when the remote returns an error status" do
      it "fetches the object and raises an error" do
        expect { subject.dereference(key_pair, object.iri, deadline: nil) }.to raise_error(Ktistec::Network::NotFoundError)
        expect(HTTP::Client.last?).to match("GET #{object.iri}")
      end
    end

    context "when the remote is unreachable" do
      let(unreachable_iri) { "https://remote/timeout-error" }

      it "fetches the object and raises an error" do
        expect { subject.dereference(key_pair, unreachable_iri, deadline: nil) }.to raise_error(Ktistec::Network::TransientError)
        expect(HTTP::Client.last?).to match("GET #{unreachable_iri}")
      end
    end

    context "when the deadline has passed" do
      it "does not fetch the object and raises an error" do
        expect { subject.dereference(key_pair, object.iri, deadline: Time.instant - 1.second) }.to raise_error(Ktistec::Network::TransientError)
        expect(HTTP::Client.last?).to be_nil
      end
    end

    context "when linked object IRI does not match requested IRI" do
      let(requested_iri) { "https://remote/objects/requested" }

      before_each { HTTP::Client.objects[requested_iri] = object.to_json_ld }

      it "fetches the object and raises an error" do
        expect { subject.dereference(key_pair, requested_iri, deadline: nil) }.to raise_error(Ktistec::JSON_LD::MismatchedIRI)
        expect(HTTP::Client.last?).to match("GET #{requested_iri}")
      end

      context "but the IRIs differ only by a trailing slash" do
        let(requested_iri) { "#{object.iri}/" }

        it "returns the object" do
          expect(subject.dereference(key_pair, requested_iri, deadline: nil)).not_to be_nil
        end
      end
    end

    context "when IRI contains a fragment" do
      let(iri) { "https://remote/objects/object#updates/123456" }

      it "does not fetch the object and raises an error" do
        expect { subject.dereference(key_pair, iri, deadline: nil) }.to raise_error(Ktistec::Model::Linked::FragmentIRI)
        expect(HTTP::Client.last?).to be_nil
      end

      context "and object is cached" do
        before_each { object.assign(iri: iri).save }

        it "returns but does not fetch the object" do
          expect(subject.dereference(key_pair, iri, ignore_cached: false, deadline: nil)).not_to be_nil
          expect(HTTP::Client.last?).to be_nil
        end

        it "fetches and raises an error" do
          expect { subject.dereference(key_pair, iri, ignore_cached: true, deadline: nil) }.to raise_error(Ktistec::Model::Linked::FragmentIRI)
          expect(HTTP::Client.last?).to be_nil
        end
      end
    end

    context "given bad JSON" do
      before_each { HTTP::Client.objects[object.iri] = "<html>" }

      it "raises an error" do
        expect { subject.dereference(key_pair, object.iri, deadline: nil) }.to raise_error(JSON::ParseException)
      end
    end

    context "given bad JSON-LD" do
      before_each { HTTP::Client.objects[object.iri] = "[]" }

      it "raises an error" do
        expect { subject.dereference(key_pair, object.iri, deadline: nil) }.to raise_error(Ktistec::JSON_LD::Error)
      end
    end

    context "given a bad JSON-LD value" do
      before_each { HTTP::Client.objects[object.iri] = %Q|{"@type":5}| }

      it "raises an error" do
        expect { subject.dereference(key_pair, object.iri, deadline: nil) }.to raise_error(Ktistec::JSON_LD::Error)
      end
    end

    context "given an unsupported type" do
      before_each { HTTP::Client.objects[object.iri] = %Q|{"as:linked":{"@type":"FooBarBaz"}}| }

      it "raises an error" do
        expect { subject.dereference(key_pair, object.iri, deadline: nil) }.to raise_error(Ktistec::JSON_LD::Error)
      end
    end
  end

  describe "#iri_matches?" do
    it "returns true when IRIs match exactly" do
      expect(LinkedModel.new(iri: "https://test.test/foo_bar").iri_matches?("https://test.test/foo_bar")).to be_true
    end

    it "returns true when IRIs match with different case" do
      expect(LinkedModel.new(iri: "https://test.test/tags/FooBar").iri_matches?("https://test.test/tags/foobar")).to be_true
    end

    it "returns false when IRIs differ" do
      expect(LinkedModel.new(iri: "https://test.test/foo_bar").iri_matches?("https://test.test/bar_baz")).to be_false
    end
  end

  describe "#uid" do
    it "returns the unique identifier" do
      expect(LinkedModel.new(iri: "https://test.test/foo_bar").uid).to eq("foo_bar")
      expect(LinkedModel.new(iri: "https://remote/foo_bar").uid).to eq("foo_bar")
    end
  end

  describe "#local?" do
    it "indicates if the instance is local" do
      expect(LinkedModel.new(iri: "https://test.test/foo_bar").local?).to be_true
      expect(LinkedModel.new(iri: "https://remote/foo_bar").local?).to be_false
    end

    it "does not treat a suffix domain as local" do
      expect(LinkedModel.new(iri: "https://test.test.evil.com/foo").local?).to be_false
    end

    it "does not treat a different scheme as local" do
      expect(LinkedModel.new(iri: "http://test.test/foo").local?).to be_false
    end

    it "does not treat a different port as local" do
      expect(LinkedModel.new(iri: "https://test.test:8443/foo").local?).to be_false
    end

    it "treats an explicit default port and no port as equivalent" do
      expect(LinkedModel.new(iri: "https://test.test:443/foo").local?).to be_true
    end

    it "treats a host that differs in case as local" do
      expect(LinkedModel.new(iri: "https://TEST.TEST/foo_bar").local?).to be_true
    end
  end

  describe "#cached?" do
    it "indicates if the instance is cached" do
      expect(LinkedModel.new(iri: "https://test.test/foo_bar").cached?).to be_false
      expect(LinkedModel.new(iri: "https://remote/foo_bar").cached?).to be_true
    end

    it "treats a suffix domain as cached" do
      expect(LinkedModel.new(iri: "https://test.test.evil.com/foo").cached?).to be_true
    end
  end

  describe ".json_response?" do
    def response_with(content_type : String?)
      headers = HTTP::Headers.new
      headers["Content-Type"] = content_type if content_type
      HTTP::Client::Response.new(200, headers: headers, body: "")
    end

    it "accepts JSON/JSON-LD/ActivityPub content types" do
      [
        %q|application/activity+json|,
        %q|application/ld+json|,
        %q|application/ld+json; profile="https://www.w3.org/ns/activitystreams"|,
        %q|application/json|,
        %q|application/json; charset=utf-8|,
        %q|APPLICATION/ACTIVITY+JSON|,
      ].each do |content_type|
        expect(Ktistec::Model::Linked.json_response?(response_with(content_type)))
          .to be_true, "expected #{content_type} to be accepted"
      end
    end

    it "rejects non-JSON content types" do
      [
        %q|text/html|,
        %q|text/html; charset=utf-8|,
        %q|text/plain|,
        %q|image/png|,
      ].each do |content_type|
        expect(Ktistec::Model::Linked.json_response?(response_with(content_type)))
          .to be_false, "expected #{content_type} to be rejected"
      end
    end

    it "accepts a response with a blank content type" do
      expect(Ktistec::Model::Linked.json_response?(response_with(""))).to be_true
    end

    it "accepts a response with a nil content type" do
      expect(Ktistec::Model::Linked.json_response?(response_with(nil))).to be_true
    end
  end
end
