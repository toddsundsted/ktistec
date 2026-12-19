require "../../../src/models/task/refresh_actor"

require "../../spec_helper/base"
require "../../spec_helper/factory"
require "../../spec_helper/network"

Spectator.describe Task::RefreshActor do
  setup_spec

  let_create(
    :actor, named: :source,
    pem_private_key: <<-KEY
      -----BEGIN PRIVATE KEY-----
      MIIBUwIBADANBgkqhkiG9w0BAQEFAASCAT0wggE5AgEAAkEAwUthNowxsin6I4GS
      6HF7T5KvpzB43yixhf6CHJJ/Atya0xXIxw3JpPbcMls2z5Mss/59uyxDG3kttbmC
      wpovJQIBEQJAZlUVWR0LQDRXP/lNxloyOS+KK1Xlo1HHZQ5E4fM0LrAa857iJLKp
      RFcGJXeCKpSOHjbFhL4EfeRi00r4fO1EnQIhAOd5ux8C/3Faw6bGbDLGKgu2+C/k
      b45JiQ5rgthisuXrAiEA1cYSGwz1wzrkKc/UY4AXosP0LhTkAatAufP+YzsKqy8C
      IQCVxzzX1MNndvcRj3Mv6aK8STcuDEgu5Emf6zaMA6DvHwIgfb/OakPb3EDCcvK5
      K3iGX76PoqLgeXPLuK2kstdvr/0CIQC7ei8o6yboqQgbsVk+Qnf6z1YPaA6hEM7M
      KvkMC2XHAw==
      -----END PRIVATE KEY-----
      KEY
  )
  let_create(:actor)

  let(options) do
    {
      source_iri:               source.iri,
      subject_iri:              actor.iri,
      sync_featured_collection: true,
    }
  end

  context "validation" do
    it "rejects missing source" do
      new_relationship = described_class.new(**options.merge({source_iri: "missing"}))
      expect(new_relationship.valid?).to be_false
      expect(new_relationship.errors.keys).to contain_exactly("source")
    end

    it "rejects missing actor" do
      new_relationship = described_class.new(**options.merge({subject_iri: "missing"}))
      expect(new_relationship.valid?).to be_false
      expect(new_relationship.errors.values.flatten).to contain_exactly("missing: missing")
    end

    it "rejects local actor" do
      actor.assign(iri: "https://test.test/actors/actor").save
      new_relationship = described_class.new(**options.merge({subject_iri: actor.iri}))
      expect(new_relationship.valid?).to be_false
      expect(new_relationship.errors.values.flatten).to contain_exactly("local: #{actor.iri}")
    end

    context "when a task already exists for that actor" do
      let!(existing) { described_class.new(**options).save }

      it "rejects task" do
        new_relationship = described_class.new(**options)
        expect(new_relationship.valid?).to be_false
        expect(new_relationship.errors.values.flatten).to contain_exactly("scheduled: #{actor.iri}")
      end

      it "rejects task if existing task is running" do
        existing.assign(running: true).save
        new_relationship = described_class.new(**options)
        expect(new_relationship.valid?).to be_false
        expect(new_relationship.errors.values.flatten).to contain_exactly("scheduled: #{actor.iri}")
      end

      it "successfully validates task if existing task is complete" do
        existing.assign(complete: true).save
        new_relationship = described_class.new(**options)
        expect(new_relationship.valid?).to be_true
      end

      it "successfully validates task if existing task has a backtrace" do
        existing.assign(backtrace: ["error"]).save
        new_relationship = described_class.new(**options)
        expect(new_relationship.valid?).to be_true
      end

      it "successfully validates a task that does not sync the featured collection" do
        new_relationship = described_class.new(**options.merge({sync_featured_collection: false}))
        expect(new_relationship.valid?).to be_true
      end
    end

    it "successfully validates task" do
      new_relationship = described_class.new(**options)
      expect(new_relationship.valid?).to be_true
    end
  end

  describe "#perform" do
    subject do
      described_class.new(
        source: source,
        actor: actor,
        sync_featured_collection: sync_featured_collection,
      )
    end

    let(sync_featured_collection) { true }

    before_each do
      HTTP::Client.actors << actor.dup.assign(username: "foobar")
    end

    it "fetches the actor" do
      subject.perform
      expect(HTTP::Client.requests).to have("GET #{actor.iri}")
    end

    it "updates the actor" do
      expect { subject.perform }
        .to change { actor.reload!.username }
    end

    context "when the actor has been deleted" do
      before_each do
        subject.save
        actor.delete!
      end

      it "does not fail" do
        expect { subject.reload!.perform }.not_to raise_error
      end
    end

    context "when the source has been deleted" do
      before_each do
        actor.up!
        subject.save
        source.delete!
      end

      it "does not mark the actor as down" do
        expect { subject.reload!.perform }.not_to change { actor.reload!.down? }.from(false)
      end
    end

    context "when the actor claims a verifiable handle" do
      let(claimed) { "#{actor.username}@remote" }

      before_each { HTTP::Client.cache[actor.iri] = actor_claiming_handle(actor, claimed).to_json }

      it "verifies and stores the handle" do
        expect { subject.perform }
          .to change { ActivityPub::Actor.find?(actor.iri).try(&.verified_handle) }
            .from(nil).to(claimed)
      end
    end

    macro make_subscription(topic, &block)
      before_each do
        spawn do
          {{topic}}.subscribe {{block}}
        rescue
        end
        Fiber.yield
      end
    end

    context "given subscriptions" do
      let(icon_notifications) { [0] }
      let(page_notifications) { [0] }

      make_subscription(Ktistec::Topic{"/actor/refresh"}) { icon_notifications[0] += 1 }
      make_subscription(Ktistec::Topic{"/actor/#{actor.id}/refresh"}) { page_notifications[0] += 1 }

      it "notifies subscribers to the actor's page" do
        expect do
          subject.perform
          Fiber.yield
        end.to change { page_notifications[0] }.by(1)
      end

      it "notifies subscribers to actor icon refreshes" do
        expect do
          subject.perform
          Fiber.yield
        end.to change { icon_notifications[0] }.by(1)
      end

      context "when refresh fails" do
        before_each { actor.assign(iri: "https://remote/returns-404") }

        it "notifies subscribers to the actor's page" do
          expect do
            subject.perform
            Fiber.yield
          end.to change { page_notifications[0] }.by(1)
        end
      end

      context "when the task does not sync the featured collection" do
        let(sync_featured_collection) { false }

        it "notifies subscribers to actor icon refreshes" do
          expect do
            subject.perform
            Fiber.yield
          end.to change { icon_notifications[0] }.by(1)
        end

        it "does not notify subscribers to the actor's page" do
          expect do
            subject.perform
            Fiber.yield
          end.not_to change { page_notifications[0] }
        end

        context "and refresh fails" do
          before_each { actor.assign(iri: "https://remote/returns-404") }

          it "does not notify subscribers to actor icon refreshes" do
            expect do
              subject.perform
              Fiber.yield
            end.not_to change { icon_notifications[0] }
          end
        end
      end
    end

    context "when actor is marked as down" do
      before_each { actor.down! }

      it "marks the actor as up" do
        expect { subject.perform }.to change { actor.reload!.down? }.from(true).to(false)
      end

      context "and refresh fails" do
        let(actor) { super.assign(iri: "https://remote/returns-404").save }

        it "does not mark the actor as up" do
          expect { subject.perform }.not_to change { actor.reload!.down? }
        end
      end
    end

    context "when actor is marked as up" do
      before_each { actor.up! }

      context "and refresh fails permanently" do
        let(actor) { super.assign(iri: "https://remote/returns-404").save }

        it "marks the actor as down" do
          expect { subject.perform }.to change { actor.reload!.down? }.from(false).to(true)
        end

        context "because the actor is served as bad JSON" do
          let(actor) { super.assign(iri: "https://remote/actors/bad-json").save }

          it "marks the actor as down" do
            expect { subject.perform }.to change { actor.reload!.down? }.from(false).to(true)
          end
        end

        context "because the actor is not an actor" do
          let(actor) { super.assign(iri: "https://remote/objects/note").save }

          before_each { HTTP::Client.objects[actor.iri] = %Q|{"@id":"#{actor.iri}","@type":"Note"}| }

          it "marks the actor as down" do
            expect { subject.perform }.to change { actor.reload!.down? }.from(false).to(true)
          end
        end

        context "because the actor is served with another id" do
          let(actor) { super.assign(iri: "https://remote/actors/requested").save }

          before_each { HTTP::Client.actors[actor.iri] = %Q|{"@id":"https://remote/actors/other","@type":"Person"}| }

          it "marks the actor as down" do
            expect { subject.perform }.to change { actor.reload!.down? }.from(false).to(true)
          end
        end

        context "because the actor's IRI has a fragment" do
          let(actor) { super.assign(iri: "https://remote/actors/fragment#main").save }

          it "marks the actor as down" do
            expect { subject.perform }.to change { actor.reload!.down? }.from(false).to(true)
          end
        end
      end

      context "and refresh fails transiently" do
        let(actor) { super.assign(iri: "https://remote/returns-503").save }

        it "does not mark the actor as down" do
          expect { subject.perform }.not_to change { actor.reload!.down? }.from(false)
        end
      end
    end

    it "records the failure if refresh fails" do
      actor.iri = "https://remote/returns-404"
      expect { subject.perform }
        .to change { subject.failures.dup }
    end

    alias Pin = Relationship::Content::Pin

    context "given a remote actor with a collection of featured posts" do
      let_create(:object, named: :object1, attributed_to: actor)
      let_create(:object, named: :object2, attributed_to: actor)
      let_create(:object, named: :object3, attributed_to: actor)

      let(featured_iri) { "https://remote/actors/actor/featured" }

      let(collection) do
        ActivityPub::Collection.new(
          iri: featured_iri,
          items_iris: [object1.iri, object2.iri],
        )
      end

      before_each do
        HTTP::Client.actors << actor.assign(featured: featured_iri)
        HTTP::Client.collections << collection
        HTTP::Client.objects << object1
        HTTP::Client.objects << object2
      end

      it "fetches the featured collection" do
        subject.perform
        expect(HTTP::Client.requests).to have("GET #{featured_iri}")
      end

      it "pins the objects in the featured collection" do
        expect { subject.perform }.to change { Pin.count }.by(2)
        expect(Pin.find?(actor: actor, object: object1)).to be_truthy
        expect(Pin.find?(actor: actor, object: object2)).to be_truthy
      end

      it "does not fetch objects that are already cached" do
        subject.perform
        expect(HTTP::Client.requests).not_to have("GET #{object1.iri}")
        expect(HTTP::Client.requests).not_to have("GET #{object2.iri}")
      end

      context "when objects are not cached" do
        before_each do
          object1.destroy
          object2.destroy
        end

        it "fetches the objects" do
          subject.perform
          expect(HTTP::Client.requests).to have("GET #{object1.iri}")
          expect(HTTP::Client.requests).to have("GET #{object2.iri}")
        end

        it "caches the objects" do
          subject.perform
          expect(ActivityPub::Object.find?(iri: object1.iri)).to be_truthy
          expect(ActivityPub::Object.find?(iri: object2.iri)).to be_truthy
        end
      end

      context "when actor already has pins" do
        let_create!(:pin_relationship, named: :pin1, actor: actor, object: object1)
        let_create!(:pin_relationship, named: :pin3, actor: actor, object: object3)

        it "keeps pins still in collection" do
          expect { subject.perform }.not_to change { !!Pin.find?(actor: actor, object: object1) }
        end

        it "removes pins no longer in collection" do
          expect { subject.perform }.to change { !!Pin.find?(actor: actor, object: object3) }.from(true).to(false)
        end

        it "adds new pins in collection" do
          expect { subject.perform }.to change { !!Pin.find?(actor: actor, object: object2) }.from(false).to(true)
        end
      end

      context "when featured collection fetch fails" do
        let_create!(:pin_relationship, actor: actor, object: object1)

        before_each do
          actor.assign(featured: "https://remote/returns-500").save
          HTTP::Client.actors << actor.assign(username: "changed")
        end

        it "refreshes the actor" do
          expect { subject.perform }.to change { actor.reload!.username }
        end

        it "keeps existing pins" do
          expect { subject.perform }.not_to change { !!Pin.find?(actor: actor, object: object1) }
        end

        it "does not fail" do
          expect { subject.perform }.not_to raise_error
        end
      end

      context "when object dereference fails" do
        before_each do
          object1.destroy
          object1.assign(iri: "https://remote/returns-500").save
          HTTP::Client.objects << object1
        end

        it "does not pin the object" do
          expect { subject.perform }.not_to change { !!Pin.find?(actor: actor, object: object1) }
        end

        it "pins the other objects in the featured collection" do
          expect { subject.perform }.to change { !!Pin.find?(actor: actor, object: object2) }.from(false).to(true)
        end
      end

      context "when an object in the featured collection is attributed to another actor" do
        let_create(:actor, named: :other)
        let_create(:object, named: :other_object, attributed_to: other)

        let(collection) do
          ActivityPub::Collection.new(
            iri: featured_iri,
            items_iris: [other_object.iri],
          )
        end

        before_each do
          HTTP::Client.objects << other_object
        end

        it "does not pin the object" do
          expect { subject.perform }.not_to change { !!Pin.find?(actor: actor, object: other_object) }
        end

        it "does not fail" do
          expect { subject.perform }.not_to raise_error
        end
      end

      context "given a paginated collection" do
        let(first_page) do
          ActivityPub::Collection.new(
            iri: "#{featured_iri}?page=1",
            items_iris: [object1.iri, object2.iri],
            next_iri: "#{featured_iri}?page=2",
          )
        end
        let(last_page) do
          ActivityPub::Collection.new(
            iri: "#{featured_iri}?page=2",
            items_iris: [object3.iri],
            prev_iri: "#{featured_iri}?page=1",
          )
        end
        let(collection) do
          ActivityPub::Collection.new(
            iri: featured_iri,
            first_iri: first_page.iri,
            last_iri: last_page.iri,
          )
        end

        before_each do
          HTTP::Client.collections << collection
          HTTP::Client.collections << first_page
          HTTP::Client.collections << last_page
          HTTP::Client.objects << object3
        end

        it "fetches every page" do
          subject.perform
          expect(HTTP::Client.requests).to have("GET #{featured_iri}?page=1")
          expect(HTTP::Client.requests).to have("GET #{featured_iri}?page=2")
        end

        it "pins the objects on every page" do
          expect { subject.perform }.to change { Pin.count }.by(3)
          expect(Pin.find?(actor: actor, object: object1)).to be_truthy
          expect(Pin.find?(actor: actor, object: object2)).to be_truthy
          expect(Pin.find?(actor: actor, object: object3)).to be_truthy
        end
      end

      context "when the task does not sync the featured collection" do
        let(sync_featured_collection) { false }

        it "does not fetch the featured collection" do
          subject.perform
          expect(HTTP::Client.requests).not_to have("GET #{actor.featured}")
        end
      end
    end
  end
end
