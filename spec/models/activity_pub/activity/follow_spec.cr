require "../../../../src/models/activity_pub/activity/follow"

require "../../../spec_helper/base"
require "../../../spec_helper/factory"

Spectator.describe ActivityPub::Activity::Follow do
  setup_spec

  subject { described_class.new(iri: "http://test.test/#{random_string}").save }

  describe "#actor" do
    it "returns an actor or actor subclass" do
      expect(typeof(subject.actor)).to eq({{(ActivityPub::Actor.all_subclasses << ActivityPub::Actor).join("|").id}})
    end
  end

  describe "#object" do
    it "returns an actor or actor subclass" do
      expect(typeof(subject.object)).to eq({{(ActivityPub::Actor.all_subclasses << ActivityPub::Actor).join("|").id}})
    end
  end

  describe "#accepted_or_rejected" do
    it "returns nil" do
      expect(subject.accepted_or_rejected?).to be_nil
    end

    context "when accepted" do
      let_create!(:accept, object: subject)

      it "returns the accept activity" do
        expect(subject.accepted_or_rejected?).to eq(accept)
      end
    end

    context "when rejected" do
      let_create!(:reject, object: subject)

      it "returns the reject activity" do
        expect(subject.accepted_or_rejected?).to eq(reject)
      end
    end

    context "state change scenarios" do
      context "when follow is first accepted then rejected" do
        let_create!(:accept, object: subject)
        let_create!(:reject, object: subject)

        it "should return the most recent reject activity" do
          expect(subject.accepted_or_rejected?).to eq(reject)
        end
      end

      context "when follow is first rejected then accepted" do
        let_create!(:reject, object: subject)
        let_create!(:accept, object: subject)

        it "should return the most recent accept activity" do
          expect(subject.accepted_or_rejected?).to eq(accept)
        end
      end

      context "when multiple accepts are received" do
        let_create!(:accept, named: :first_accept, object: subject)
        let_create!(:accept, named: :second_accept, object: subject)

        it "should return the most recent accept activity" do
          expect(subject.accepted_or_rejected?).to eq(second_accept)
        end
      end

      context "when multiple rejects are received" do
        let_create!(:reject, named: :first_reject, object: subject)
        let_create!(:reject, named: :second_reject, object: subject)

        it "should return the most recent reject activity" do
          expect(subject.accepted_or_rejected?).to eq(second_reject)
        end
      end
    end
  end

  describe "#make_undo_activity" do
    let_build(:actor)
    let_build(:actor, named: :object)

    before_each { subject.assign(actor: actor, object: object, to: nil) }

    it "addresses (to) the followed actor" do
      expect(subject.make_undo_activity.to).to eq([object.iri])
    end

    context "given a subject with cc and audience" do
      before_each { subject.assign(cc: ["cc_iri"], audience: ["audience_iri"]) }

      it "does not copy the subject's cc" do
        expect(subject.make_undo_activity.cc).to eq([] of String)
      end

      it "does not copy the subject's audience" do
        expect(subject.make_undo_activity.audience).to be_nil
      end
    end
  end

  context "validations" do
    let_build(:actor)
    let_build(:actor, named: :object, inbox: nil)

    it "validates the actor is local" do
      activity = subject.assign(actor: actor, object: object)
      expect(activity.valid_for_send?).to be_false
      expect(activity.errors["activity"]).to contain("actor must be local")
    end

    it "validates the object has an inbox" do
      activity = subject.assign(actor: actor, object: object)
      expect(activity.valid_for_send?).to be_false
      expect(activity.errors["activity"]).to contain("object must have an inbox")
    end

    it "passes validation" do
      actor.assign(iri: "https://test.test/actors/foo_bar")
      object.assign(iri: "https://remote/", inbox: "https://remote/inbox")
      activity = subject.assign(actor: actor, object: object)
      expect(activity.valid_for_send?).to be_true
      expect(activity.errors["activity"]?).to be_nil
    end
  end
end
