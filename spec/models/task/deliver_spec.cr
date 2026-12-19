require "../../../src/models/task/deliver"

require "../../spec_helper/base"
require "../../spec_helper/factory"
require "../../spec_helper/network"

Spectator.describe Task::Deliver do
  setup_spec

  let(sender) do
    register.actor
  end

  let_build(:activity)

  context "validation" do
    let!(options) do
      {source_iri: sender.save.iri, subject_iri: activity.save.iri}
    end

    it "rejects missing sender" do
      new_relationship = described_class.new(**options.merge({source_iri: "missing"}))
      expect(new_relationship.valid?).to be_false
      expect(new_relationship.errors.keys).to contain("sender")
    end

    it "rejects missing activity" do
      new_relationship = described_class.new(**options.merge({subject_iri: "missing"}))
      expect(new_relationship.valid?).to be_false
      expect(new_relationship.errors.keys).to contain("activity")
    end

    it "successfully validates instance" do
      new_relationship = described_class.new(**options)
      expect(new_relationship.valid?).to be_true
    end
  end

  describe "#sender" do
    before_each do
      sender.save.delete!
      activity.save
    end

    it "resolves a deleted sender" do
      task = described_class.new(source_iri: sender.iri, subject_iri: activity.iri)
      expect(task.sender.iri).to eq(sender.iri)
    end
  end

  subject do
    described_class.new(
      sender: sender,
      activity: activity,
    )
  end

  describe "#recipients" do
    it "persists recipients across save and reload" do
      task = described_class.new(sender: sender.save, activity: activity.save, recipients: ["https://example/recipient"]).save
      expect(described_class.find(task.id).recipients).to eq(["https://example/recipient"]) # ameba:disable Ktistec/PreferReloadInSpecs
    end

    it "returns an empty array when no recipients are stored" do
      expect(subject.recipients).to be_empty
    end
  end

  describe "#perform" do
    context "given a recipient" do
      let_create!(:actor, named: :recipient, iri: "https://remote/actors/recipient", inbox: "https://remote/actors/recipient/inbox")

      before_each do
        subject.recipients = [recipient.iri]
        subject.assign(sender: sender.save, activity: activity.save).save
      end

      it "delivers the activity" do
        subject.reload!.perform
        expect(HTTP::Client.requests).to have("POST https://remote/actors/recipient/inbox")
      end

      context "and the activity has been undone" do
        before_each { activity.undo! }

        it "does not deliver the activity" do
          subject.reload!.perform
          expect(HTTP::Client.requests).not_to have("POST https://remote/actors/recipient/inbox")
        end
      end

      context "that fails transiently" do
        before_each { recipient.assign(inbox: "https://remote/returns-503").save }

        it "schedules a retry" do
          subject.reload!.perform
          expect(subject.next_attempt_at).not_to be_nil
        end
      end
    end
  end
end
