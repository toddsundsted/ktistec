require "../../../src/models/activity_pub/activity"
require "../../../src/models/activity_pub/object"

require "../../spec_helper/base"
require "../../spec_helper/factory"

class FooBarActivity < ActivityPub::Activity
  belongs_to object, class_name: ActivityPub::Object, foreign_key: object_iri, primary_key: iri
  belongs_to target, class_name: ActivityPub::Activity, foreign_key: target_iri, primary_key: iri
  belongs_to instrument, class_name: ActivityPub::Object, foreign_key: instrument_iri, primary_key: iri
  belongs_to result, class_name: ActivityPub::Object, foreign_key: result_iri, primary_key: iri
end

Spectator.describe ActivityPub::Activity do
  setup_spec

  context "when validating" do
    it "is valid" do
      expect(described_class.new(iri: "https://test.test/#{random_string}").valid?).to be_true
    end

    it "rejects an IRI with an unsafe URL scheme" do
      activity = described_class.new(iri: "javascript:alert(1)")
      expect(activity.valid?).to be_false
      expect(activity.errors["iri"].first).to start_with("has an unsafe URL scheme")
    end
  end

  let(json) do
    <<-JSON
      {
        "@context":[
          "https://www.w3.org/ns/activitystreams"
        ],
        "@id":"https://test.test/foo_bar",
        "@type":"FooBarActivity",
        "published":"2016-02-15T10:20:30Z",
        "actor":"actor link",
        "object":"object link",
        "target":"target link",
        "instrument":"instrument link",
        "result":"result link",
        "to":"to link",
        "cc":["cc link"],
        "audience":["audience link"],
        "summary":"abc"
      }
    JSON
  end

  describe ".from_json_ld" do
    it "instantiates the subclass" do
      activity = described_class.from_json_ld(json)
      expect(activity.class).to eq(FooBarActivity)
    end

    it "creates a new instance" do
      activity = described_class.from_json_ld(json).save
      expect(activity.iri).to eq("https://test.test/foo_bar")
      expect(activity.published).to eq(Time.utc(2016, 2, 15, 10, 20, 30))
      expect(activity.actor_iri).to eq("actor link")
      expect(activity.object_iri).to eq("object link")
      expect(activity.target_iri).to eq("target link")
      expect(activity.instrument_iri).to eq("instrument link")
      expect(activity.result_iri).to eq("result link")
      expect(activity.to).to eq(["to link"])
      expect(activity.cc).to eq(["cc link"])
      expect(activity.audience).to eq(["audience link"])
      expect(activity.summary).to eq("abc")
    end

    context "given a published offset written as +0100 rather than +01:00" do
      let(json) { super.gsub("2016-02-15T10:20:30Z", "2016-02-15T10:20:30+0100") }

      it "parses the timestamp" do
        expect(described_class.from_json_ld(json).published).to eq(Time.utc(2016, 2, 15, 9, 20, 30))
      end
    end

    context "when addressed to the public collection" do
      it "is visible" do
        json = self.json.gsub("to link", "https://www.w3.org/ns/activitystreams#Public")
        activity = described_class.from_json_ld(json).save
        expect(activity.visible).to be_true
      end
    end

    context "when addressed to the public collection" do
      it "is visible when to includes as:Public" do
        json = self.json.gsub("to link", "as:Public")
        activity = described_class.from_json_ld(json).save
        expect(activity.visible).to be_true
      end
    end

    context "when addressed to the public collection" do
      it "is visible when to includes as:Public" do
        json = self.json.gsub("to link", "Public")
        activity = described_class.from_json_ld(json).save
        expect(activity.visible).to be_true
      end
    end
  end

  describe "#from_json_ld" do
    it "updates an existing instance" do
      activity = described_class.new.from_json_ld(json).save
      expect(activity.iri).to eq("https://test.test/foo_bar")
      expect(activity.published).to eq(Time.utc(2016, 2, 15, 10, 20, 30))
      expect(activity.actor_iri).to eq("actor link")
      expect(activity.object_iri).to eq("object link")
      expect(activity.target_iri).to eq("target link")
      expect(activity.instrument_iri).to eq("instrument link")
      expect(activity.result_iri).to eq("result link")
      expect(activity.to).to eq(["to link"])
      expect(activity.cc).to eq(["cc link"])
      expect(activity.audience).to eq(["audience link"])
      expect(activity.summary).to eq("abc")
    end

    context "given a published offset written as +0100 rather than +01:00" do
      let(json) { super.gsub("2016-02-15T10:20:30Z", "2016-02-15T10:20:30+0100") }

      it "parses the timestamp" do
        expect(described_class.new.from_json_ld(json).published).to eq(Time.utc(2016, 2, 15, 9, 20, 30))
      end
    end

    context "when addressed to the public collection" do
      it "is visible" do
        json = self.json.gsub("cc link", "https://www.w3.org/ns/activitystreams#Public")
        activity = described_class.new.from_json_ld(json).save
        expect(activity.visible).to be_true
      end
    end

    context "when addressed to the public collection" do
      it "is visible when cc includes as:Public" do
        json = self.json.gsub("cc link", "as:Public")
        activity = described_class.new.from_json_ld(json).save
        expect(activity.visible).to be_true
      end
    end

    context "when addressed to the public collection" do
      it "is visible when cc includes Public" do
        json = self.json.gsub("cc link", "Public")
        activity = described_class.new.from_json_ld(json).save
        expect(activity.visible).to be_true
      end
    end
  end

  describe "#make_undo_activity" do
    let_build(:actor)

    subject do
      described_class.new(
        iri: "https://test.test/activities/activity",
        actor: actor,
        to: ["to_iri"],
        cc: ["cc_iri"],
        audience: ["audience_iri"],
      )
    end

    it "instantiates an undo activity for the subject" do
      expect(subject.make_undo_activity).to be_a(ActivityPub::Activity::Undo)
    end

    it "assigns the subject's actor as the actor" do
      expect(subject.make_undo_activity.actor).to eq(actor)
    end

    it "assigns the subject as the object" do
      expect(subject.make_undo_activity.object).to eq(subject)
    end

    it "copies the subject's to" do
      expect(subject.make_undo_activity.to).to eq(["to_iri"])
    end

    it "copies the subject's cc" do
      expect(subject.make_undo_activity.cc).to eq(["cc_iri"])
    end

    it "copies the subject's audience" do
      expect(subject.make_undo_activity.audience).to eq(["audience_iri"])
    end

    context "given a subject that is visible" do
      before_each { subject.assign(visible: true) }

      it "is visible" do
        expect(subject.make_undo_activity.visible).to be_true
      end
    end

    context "given a subject that is not visible" do
      before_each { subject.assign(visible: false) }

      it "is not visible" do
        expect(subject.make_undo_activity.visible).to be_false
      end
    end
  end

  describe "#to_json_ld" do
    it "renders an identical instance" do
      activity = described_class.from_json_ld(json)
      expect(described_class.from_json_ld(activity.to_json_ld)).to eq(activity)
    end

    let_build(:actor)
    let_build(:object)
    let_build(:activity, named: target)
    let_build(:object, named: instrument)
    let_build(:object, named: result)

    let(activity) do
      FooBarActivity.new(
        actor: actor,
        object: object,
        target: target,
        instrument: instrument,
        result: result,
      )
    end

    it "renders object, target, instrument, and result recursively by default" do
      json = JSON.parse(activity.to_json_ld)
      expect(json["actor"].as_s?).to be_truthy
      expect(json["object"].as_h?).to be_truthy
      expect(json["target"].as_h?).to be_truthy
      expect(json["instrument"].as_h?).to be_truthy
      expect(json["result"].as_h?).to be_truthy
    end

    it "renders everything recursively if true" do
      json = JSON.parse(activity.to_json_ld(recursive: true))
      expect(json["actor"].as_h?).to be_truthy
      expect(json["object"].as_h?).to be_truthy
      expect(json["target"].as_h?).to be_truthy
      expect(json["instrument"].as_h?).to be_truthy
      expect(json["result"].as_h?).to be_truthy
    end

    it "renders nothing recursively if false" do
      json = JSON.parse(activity.to_json_ld(recursive: false))
      expect(json["actor"].as_s?).to be_truthy
      expect(json["object"].as_s?).to be_truthy
      expect(json["target"].as_s?).to be_truthy
      expect(json["instrument"].as_s?).to be_truthy
      expect(json["result"].as_s?).to be_truthy
    end

    context "when the object and result are special" do
      before_each do
        object.assign(special: "foobar")
        result.assign(special: "foobar")
        activity.assign(iri: "https://test.test/activities/foobar").save
      end

      it "renders object recursively" do
        json = JSON.parse(activity.reload!.to_json_ld)
        expect(json["object"].as_h?).to be_truthy
      end

      it "renders result recursively" do
        json = JSON.parse(activity.reload!.to_json_ld)
        expect(json["result"].as_h?).to be_truthy
      end
    end

    context "when audience is multiple values" do
      before_each { activity.audience = ["audience link 1", "audience link 2"] }

      it "renders audience as an array" do
        json = JSON.parse(activity.to_json_ld)
        expect(json["audience"].as_a?).to be_truthy
      end
    end

    context "when audience is a single value" do
      before_each { activity.audience = ["audience link"] }

      it "renders audience as a string" do
        json = JSON.parse(activity.to_json_ld)
        expect(json["audience"].as_s?).to be_truthy
      end
    end
  end
end

Spectator.describe ActivityPub::Activity::ModelHelper do
  let(json) do
    # `@type` must be a type in `MAY_EMBED_OBJECT`
    <<-JSON
      {
        "@context":[
          "https://www.w3.org/ns/activitystreams"
        ],
        "@id":"https://test.test/foo_bar",
        "@type":"Create",
        "actor":{
          "id":"actor link",
          "type":"Actor"
        },
        "object":{
          "@id":"object link",
          "@type":"Object"
        },
        "target":{
          "@id":"target link",
          "@type":"Activity"
        },
        "instrument":{
          "@id":"instrument link",
          "@type":"Object"
        },
        "result":{
          "@id":"result link",
          "@type":"Object"
        }
      }
    JSON
  end

  describe ".from_json_ld" do
    let(activity) { described_class.from_json_ld(json) }

    it "populates actor_iri" do
      expect(activity["actor_iri"]).to eq("actor link")
    end

    it "does not populate actor" do
      expect(activity.has_key?("actor")).to be_false
    end

    context "given an actor with the same host" do
      let(json) do
        super.gsub(%q|"id":"actor link"|, %q|"id":"https://test.test/actor"|)
      end

      it "populates actor" do
        expect(activity["actor"]).to be_a(ActivityPub::Actor)
        expect(activity["actor"].as(ActivityPub::Actor).iri).to eq("https://test.test/actor")
      end
    end

    it "populates object_iri" do
      expect(activity["object_iri"]).to eq("object link")
    end

    it "does not populate object" do
      expect(activity.has_key?("object")).to be_false
    end

    context "given an object with the same host" do
      let(json) do
        super
          .gsub(%q|"id":"actor link"|, %q|"id":"https://test.test/actor"|)
          .gsub(%q|"@id":"object link"|, %q|"@id":"https://test.test/object"|)
      end

      it "populates object" do
        expect(activity["object"]).to be_a(ActivityPub::Object)
        expect(activity["object"].as(ActivityPub::Object).iri).to eq("https://test.test/object")
      end

      context "but a different scheme" do
        let(json) do
          super.gsub(%q|"@id":"https://test.test/object"|, %q|"@id":"http://test.test/object"|)
        end

        it "does not populate object" do
          expect(activity["object_iri"]).to eq("http://test.test/object")
          expect(activity.has_key?("object")).to be_false
        end
      end

      # the other member of `MAY_EMBED_OBJECT`
      context "and the activity is an update" do
        let(json) do
          super.gsub(%q|"@type":"Create"|, %q|"@type":"Update"|)
        end

        it "populates object" do
          expect(activity["object"]).to be_a(ActivityPub::Object)
        end
      end

      # not a member of `MAY_EMBED_OBJECT`
      context "but the activity is a like" do
        let(json) do
          super.gsub(%q|"@type":"Create"|, %q|"@type":"Like"|)
        end

        it "does not populate object" do
          expect(activity.has_key?("object")).to be_false
        end

        it "populates object_iri" do
          expect(activity["object_iri"]).to eq("https://test.test/object")
        end
      end
    end

    context "given an object on the activity's host but not the actor's" do
      let(json) do
        super
          .gsub(%q|"id":"actor link"|, %q|"id":"https://other.test/actor"|)
          .gsub(%q|"@id":"object link"|, %q|"@id":"https://test.test/object"|)
      end

      it "does not populate object" do
        expect(activity.has_key?("object")).to be_false
      end

      it "still populates object_iri" do
        expect(activity["object_iri"]).to eq("https://test.test/object")
      end
    end

    context "given an object on the actor's host but not the activity's" do
      let(json) do
        super
          .gsub(%q|"@id":"https://test.test/foo_bar"|, %q|"@id":"https://other.test/foo_bar"|)
          .gsub(%q|"id":"actor link"|, %q|"id":"https://test.test/actor"|)
          .gsub(%q|"@id":"object link"|, %q|"@id":"https://test.test/object"|)
      end

      it "does not populate object" do
        expect(activity.has_key?("object")).to be_false
      end

      it "still populates object_iri" do
        expect(activity["object_iri"]).to eq("https://test.test/object")
      end
    end

    it "populates target_iri" do
      expect(activity["target_iri"]).to eq("target link")
    end

    it "does not populate target" do
      expect(activity.has_key?("target")).to be_false
    end

    context "given a target with the same host" do
      let(json) do
        super
          .gsub(%q|"id":"actor link"|, %q|"id":"https://test.test/actor"|)
          .gsub(%q|"@id":"target link"|, %q|"@id":"https://test.test/target"|)
      end

      it "populates target" do
        expect(activity["target"]).to be_a(ActivityPub::Activity)
        expect(activity["target"].as(ActivityPub::Activity).iri).to eq("https://test.test/target")
      end
    end

    it "populates instrument_iri" do
      expect(activity["instrument_iri"]).to eq("instrument link")
    end

    it "does not populate instrument" do
      expect(activity.has_key?("instrument")).to be_false
    end

    context "given an instrument with the same host" do
      let(json) do
        super
          .gsub(%q|"id":"actor link"|, %q|"id":"https://test.test/actor"|)
          .gsub(%q|"@id":"instrument link"|, %q|"@id":"https://test.test/instrument"|)
      end

      it "populates instrument" do
        expect(activity["instrument"]).to be_a(ActivityPub::Object)
        expect(activity["instrument"].as(ActivityPub::Object).iri).to eq("https://test.test/instrument")
      end
    end

    it "populates result_iri" do
      expect(activity["result_iri"]).to eq("result link")
    end

    it "does not populate result" do
      expect(activity.has_key?("result")).to be_false
    end

    context "given a result with the same host" do
      let(json) do
        super
          .gsub(%q|"id":"actor link"|, %q|"id":"https://test.test/actor"|)
          .gsub(%q|"@id":"result link"|, %q|"@id":"https://test.test/result"|)
      end

      it "populates result" do
        expect(activity["result"]).to be_a(ActivityPub::Object)
        expect(activity["result"].as(ActivityPub::Object).iri).to eq("https://test.test/result")
      end
    end
  end
end
