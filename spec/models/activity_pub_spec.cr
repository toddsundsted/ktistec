require "../../src/models/activity_pub"
require "../../src/models/activity_pub/actor/person"
require "../../src/models/activity_pub/collection"
require "../../src/models/activity_pub/object/article"
require "../../src/models/activity_pub/object/note"

require "../spec_helper/base"
require "../spec_helper/factory"

Spectator.describe ActivityPub do
  setup_spec

  describe ".from_json_ld" do
    it "raises an error if the type is not specified" do
      expect { described_class.from_json_ld("{}") }.to raise_error(NotImplementedError)
    end

    it "defaults the instance to the specified class" do
      expect(described_class.from_json_ld("{}", default: ActivityPub::Collection)).to be_a(ActivityPub::Collection)
    end

    it "defaults the instance to the specified class" do
      expect(described_class.from_json_ld(%q[{"@type":"FooBar"}], default: ActivityPub::Collection)).to be_a(ActivityPub::Collection)
    end

    it "raises an error if the type is not supported" do
      expect { described_class.from_json_ld(%q[{"@type":"FooBar"}]) }.to raise_error(NotImplementedError)
    end

    it "raises an error if the type is not a string" do
      expect { described_class.from_json_ld(%q[{"@type":123}]) }.to raise_error(Ktistec::JSON_LD::Error)
    end

    it "raises an error if the id is not a string" do
      expect { described_class.from_json_ld(%q[{"@type":"Note","@id":123}]) }.to raise_error(Ktistec::JSON_LD::Error)
    end

    context "given an embedded node of the wrong type" do
      let(json) { %q|{"@context":"https://www.w3.org/ns/activitystreams","id":"https://remote/activity","type":"Create","actor":{"id":"https://remote/note","type":"Note"}}| } # not an actor

      it "raises an error" do
        expect { described_class.from_json_ld(json) }.to raise_error(Ktistec::JSON_LD::Error)
      end

      context "and the activity is already saved" do
        let_create!(:create, iri: "https://remote/activity")

        it "raises an error" do
          expect { described_class.from_json_ld(json) }.to raise_error(Ktistec::JSON_LD::Error)
        end
      end
    end

    it "instantiates the correct subclass" do
      expect(described_class.from_json_ld(%q[{"@type":"Person"}])).to be_a(ActivityPub::Actor::Person)
      expect(described_class.from_json_ld(%q[{"@type":"Note"}])).to be_a(ActivityPub::Object::Note)
    end

    context "given aliases" do
      pre_condition do
        expect(ActivityPub::Actor::ALIASES).to have("ActivityPub::Actor::Organization")
        expect(ActivityPub::Object::ALIASES).to have("ActivityPub::Object::Place")
      end

      it "instantiates the base class" do
        expect(described_class.from_json_ld(%q[{"@type":"Organization"}])).to be_a(ActivityPub::Actor)
        expect(described_class.from_json_ld(%q[{"@type":"Place"}])).to be_a(ActivityPub::Object)
      end

      it "persists the correct type" do
        actor = described_class.from_json_ld(%q[{"@type":"Organization"}]).as(ActivityPub::Actor)
        expect(actor.type).to eq("ActivityPub::Actor::Organization")
      end

      it "persists the correct type" do
        object = described_class.from_json_ld(%q[{"@type":"Place"}]).as(ActivityPub::Object)
        expect(object.type).to eq("ActivityPub::Object::Place")
      end
    end

    let_create(:activity)

    it "creates an instance if one doesn't exist" do
      json = %q[{"@id":"https://test.test/bar_foo","@type":"Activity"}]
      expect { described_class.from_json_ld(json).save }.to change { ActivityPub::Activity.count }.by(1)
    end

    it "updates the instance if it already exists" do
      json = %Q[{"@context":"https://www.w3.org/ns/activitystreams","@id":"#{activity.iri}","@type":"Activity","summary":"foo bar baz"}]
      expect { described_class.from_json_ld(json).save }.to change { activity.reload!.summary }
    end

    context "given a deleted object" do
      let_create(:note, named: :deleted_object, content: "original")

      let(json) { %Q[{"@context":"https://www.w3.org/ns/activitystreams","@id":"#{deleted_object.iri}","@type":"Note","content":"changed"}] }

      before_each { deleted_object.delete! }

      it "reuses the existing record" do
        expect(described_class.from_json_ld(json).as(ActivityPub::Object).id).to eq(deleted_object.id)
      end

      it "leaves it deleted" do
        described_class.from_json_ld(json).save
        expect(ActivityPub::Object.find?(deleted_object.iri)).to be_nil
      end

      it "does not apply the incoming attributes" do
        described_class.from_json_ld(json).save
        expect(ActivityPub::Object.find?(deleted_object.iri, include_deleted: true).try(&.content)).to eq("original")
      end

      context "and the payload declares a different type" do
        let(json) { %Q[{"@context":"https://www.w3.org/ns/activitystreams","@id":"#{deleted_object.iri}","@type":"Article","content":"changed"}] }

        it "leaves it deleted" do
          described_class.from_json_ld(json).save
          expect(ActivityPub::Object.find?(deleted_object.iri)).to be_nil
        end

        it "does not apply the incoming attributes" do
          described_class.from_json_ld(json).save
          expect(ActivityPub::Object.find?(deleted_object.iri, include_deleted: true).try(&.content)).to eq("original")
        end
      end
    end

    context "given a special object" do
      let_create(:note, named: :special_object, special: "foobar")

      let(json) { %Q[{"@context":"https://www.w3.org/ns/activitystreams","@id":"#{special_object.iri}","@type":"Note","content":"changed"}] }

      it "reuses the existing record" do
        expect(described_class.from_json_ld(json).as(ActivityPub::Object).id).to eq(special_object.id)
      end
    end

    context "given an undone activity" do
      let_create(:activity, named: :undone_activity, summary: "original")

      let(json) { %Q[{"@context":"https://www.w3.org/ns/activitystreams","@id":"#{undone_activity.iri}","@type":"Activity","summary":"changed"}] }

      before_each { undone_activity.undo! }

      it "reuses the existing record" do
        expect(described_class.from_json_ld(json).as(ActivityPub::Activity).id).to eq(undone_activity.id)
      end

      it "leaves it undone" do
        described_class.from_json_ld(json).save
        expect(ActivityPub::Activity.find?(undone_activity.iri)).to be_nil
      end

      it "does not apply the incoming attributes" do
        described_class.from_json_ld(json).save
        expect(ActivityPub::Activity.find?(undone_activity.iri, include_undone: true).try(&.summary)).to eq("original")
      end
    end
  end

  def expand_as(body)
    Ktistec::JSON_LD.expand(JSON.parse(%<{"@context":"https://www.w3.org/ns/activitystreams",#{body}}>))
  end

  describe ".dig_text?" do
    let(name) { "https://www.w3.org/ns/activitystreams#name" }

    context "given no value" do
      let(json) { expand_as(%<"@type":"Note">) }

      it "returns nil" do
        expect(described_class.dig_text?(json, name)).to be_nil
      end
    end

    context "given a plain string value" do
      let(json) { expand_as(%<"name":"Foo Bar Baz">) }

      it "returns the value" do
        expect(described_class.dig_text?(json, name)).to eq("Foo Bar Baz")
      end
    end

    context "given a language map without an undetermined entry" do
      let(json) { expand_as(%<"nameMap":{"fr":"Foo Bàr Bàz"}>) }

      it "returns a tagged entry" do
        expect(described_class.dig_text?(json, name)).to eq("Foo Bàr Bàz")
      end
    end

    context "given both a plain string and a language map" do
      let(json) { expand_as(%<"name":"Foo Bar Baz","nameMap":{"fr":"Foo Bàr Bàz"}>) }

      it "prefers the undetermined entry" do
        expect(described_class.dig_text?(json, name)).to eq("Foo Bar Baz")
      end
    end

    context "given a value object" do
      let(json) { expand_as(%<"name":{"@value":"Foo Bar Baz","@language":"en"}>) }

      it "returns the value" do
        expect(described_class.dig_text?(json, name)).to eq("Foo Bar Baz")
      end
    end

    context "given a sender-arrayed plain string" do
      let(json) { expand_as(%<"name":["Foo Bar Baz"]>) }

      it "returns the value" do
        expect(described_class.dig_text?(json, name)).to eq("Foo Bar Baz")
      end
    end
  end
end
