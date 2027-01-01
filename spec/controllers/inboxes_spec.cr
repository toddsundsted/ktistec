require "../../src/models/activity_pub/object/note"
require "../../src/models/activity_pub/object/tombstone"
require "../../src/controllers/inboxes"

require "../spec_helper/controller"
require "../spec_helper/factory"
require "../spec_helper/network"

class InboxesController
  def self.resolve_signer(key_pair, key_id : String, deadline)
    resolve_signer(key_pair, key_id, "spec", Transient.new, deadline)
  end

  def self.find_or_dereference_actor(key_pair, iri, require_key)
    find_or_dereference_actor(key_pair, iri, "spec", Transient.new, nil, require_key)
  end

  def self.cache_referenced_object(key_pair, iri, deadline)
    cache_referenced_object(key_pair, iri, "spec", Transient.new, deadline)
  end

  def self.object_gone_at_origin?(key_pair, iri, deadline)
    object_gone_at_origin?(key_pair, iri, Transient.new, deadline)
  end
end

Spectator.describe InboxesController do
  setup_spec

  after_each do
    Ktistec::Server.clear_shutdown!
  end

  PUBLIC = "https://www.w3.org/ns/activitystreams#Public"

  describe ".resolve_signer" do
    let_create(:actor, named: :other, with_keys: true)

    let(expired) { Time.instant - 1.second }

    let(key_id) { "https://remote/keys/key" }

    context "when the time budget is exhausted" do
      it "makes no request" do
        expect { described_class.resolve_signer(other, key_id, expired) }
          .not_to change { HTTP::Client.requests.size }
      end

      it "resolves no signer" do
        expect(described_class.resolve_signer(other, key_id, expired)).to be_nil
      end
    end
  end

  describe ".find_or_dereference_actor" do
    let_create(:actor, named: :other, with_keys: true)

    context "given a cached actor" do
      let_create(:actor, named: :cached)

      before_each { HTTP::Client.actors << cached }

      it "returns the actor" do
        actor, _ = described_class.find_or_dereference_actor(other, cached.iri, require_key: false)
        expect(actor).to eq(cached)
      end

      it "does not fetch the actor" do
        described_class.find_or_dereference_actor(other, cached.iri, require_key: false)
        expect(HTTP::Client.requests).not_to have("GET #{cached.iri}")
      end

      context "without a key" do
        pre_condition { expect(cached.pem_public_key).to be_nil }

        it "fetches the actor" do
          described_class.find_or_dereference_actor(other, cached.iri, require_key: true)
          expect(HTTP::Client.requests).to have("GET #{cached.iri}")
        end
      end
    end

    context "given an uncached actor" do
      let_build(:actor, named: :uncached)

      before_each { HTTP::Client.actors << uncached }

      it "fetches the actor" do
        described_class.find_or_dereference_actor(other, uncached.iri, require_key: false)
        expect(HTTP::Client.requests).to have("GET #{uncached.iri}")
      end

      it "saves the actor" do
        expect { described_class.find_or_dereference_actor(other, uncached.iri, require_key: false) }
          .to change { ActivityPub::Actor.count(iri: uncached.iri) }.by(1)
      end

      context "that claims a handle" do
        let(claimed) { "#{uncached.username}@remote" }

        before_each { HTTP::Client.cache[uncached.iri] = actor_claiming_handle(uncached, claimed).to_json }

        it "stores the handle" do
          described_class.find_or_dereference_actor(other, uncached.iri, require_key: false)
          expect(ActivityPub::Actor.find(uncached.iri).verified_handle).to eq(claimed)
        end

        context "that resolves to another actor" do
          before_each { Ktistec::WebFinger.resolve(claimed, to: "https://example/actor") }

          it "does not store the handle" do
            described_class.find_or_dereference_actor(other, uncached.iri, require_key: false)
            expect(ActivityPub::Actor.find(uncached.iri).verified_handle).to be_nil
          end
        end
      end
    end
  end

  describe ".cache_referenced_object" do
    let_create(:actor, named: :other, with_keys: true)

    let(expired) { Time.instant - 1.second }

    let(iri) { "https://remote/objects/object" }

    context "when the time budget is exhausted" do
      it "makes no request" do
        expect { described_class.cache_referenced_object(other, iri, expired) }
          .not_to change { HTTP::Client.requests.size }
      end
    end
  end

  describe ".object_gone_at_origin?" do
    let_create(:actor, named: :other, with_keys: true)

    let(expired) { Time.instant - 1.second }

    let(iri) { "https://remote/objects/object" }

    context "when the time budget is exhausted" do
      it "makes no request" do
        expect { described_class.object_gone_at_origin?(other, iri, expired) }
          .not_to change { HTTP::Client.requests.size }
      end

      it "does not report the object gone" do
        expect(described_class.object_gone_at_origin?(other, iri, expired)).to be_false
      end
    end
  end

  describe "POST /inbox" do
    # actor with keys is cached
    let_create(:actor, named: :other, with_keys: true)

    let_build(:create, named: :activity, actor: other)

    let(json_ld) { activity.to_json_ld(true) }

    let(headers) { Ktistec::Signature.sign(other, "https://test.test/inbox", json_ld, "application/json") }

    it "returns 503 if the server has no accounts" do
      post "/inbox", headers, json_ld
      expect(response.status_code).to eq(503)
    end

    context "given an account" do
      let!(actor) { register.actor }

      let!(second_account) { register.actor }

      it "is successful" do
        post "/inbox", headers, json_ld
        expect(response.status_code).to eq(200)
      end

      it "saves the activity" do
        expect { post "/inbox", headers, json_ld }
          .to change { ActivityPub::Activity.count(iri: activity.iri) }.by(1)
      end

      it "does not put the activity in an inbox" do
        post "/inbox", headers, json_ld
        expect(Relationship::Content::Inbox.count).to eq(0)
      end

      context "and the activity is unsigned" do
        let(headers) { HTTP::Headers{"Content-Type" => "application/json"} }

        before_each { HTTP::Client.activities << activity }

        let(retrieval) { HTTP::Client.requests.find! { |request| request.resource == activity.iri } }

        it "retrieves the activity from the origin" do
          post "/inbox", headers, json_ld
          expect(HTTP::Client.requests).to have("GET #{activity.iri}")
        end

        it "signs the retrieval with the local account" do
          post "/inbox", headers, json_ld
          expect(retrieval.headers["Signature"]).to contain(%Q|keyId="#{actor.iri}#main-key"|)
        end

        # `Ktistec::Recipients.semantic_recipient?` decides which account
        # an activity implicates, and that varies by type. an accept is
        # the example used here.

        context "and the activity implicates a local account" do
          let!(follower) { register.actor }

          let_create!(:follow, actor: follower, object: other)

          let_build(:accept, named: :activity, actor: other, object: follow)

          it "signs the retrieval with the implicated account" do
            post "/inbox", headers, json_ld
            expect(retrieval.headers["Signature"]).to contain(%Q|keyId="#{follower.iri}#main-key"|)
          end
        end
      end

      context "and the activity addresses the account" do
        before_each { activity.to = [actor.iri] }

        it "puts the activity in the first account's inbox" do
          expect { post "/inbox", headers, json_ld }
            .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
        end

        it "does not put the activity in the second account's inbox" do
          expect { post "/inbox", headers, json_ld }
            .not_to change { Relationship::Content::Inbox.count(from_iri: second_account.iri) }
        end
      end

      context "and the activity addresses both accounts" do
        before_each { activity.to = [actor.iri, second_account.iri] }

        it "puts the activity in the first account's inbox" do
          expect { post "/inbox", headers, json_ld }
            .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
        end

        it "puts the activity in the second account's inbox" do
          expect { post "/inbox", headers, json_ld }
            .to change { Relationship::Content::Inbox.count(from_iri: second_account.iri) }.by(1)
        end
      end

      context "and the activity undoes a follow of a terminated account" do
        let!(terminated) { register }

        let_create!(:follow, actor: other, object: terminated.actor)
        let_create!(:follow_relationship, actor: other, object: terminated.actor)

        let_build(:undo, named: :activity, actor: other, object: follow)

        before_each do
          terminated.actor.delete!
          terminated.destroy
        end

        it "destroys the follow relationship" do
          expect { post "/inbox", headers, json_ld }
            .to change { Relationship::Social::Follow.count(from_iri: other.iri) }.by(-1)
        end

        it "is successful" do
          post "/inbox", headers, json_ld
          expect(response.status_code).to eq(200)
        end
      end
    end
  end

  describe "POST /actors/:username/inbox" do
    let!(actor) { register.actor }

    # actor with keys is cached
    let_create(:actor, named: :other, with_keys: true)

    # don't directly associate the activity with the actor, yet
    let_build(:activity, actor_iri: other.iri)

    let(headers) { HTTP::Headers{"Content-Type" => "application/json"} }

    it "returns 410 if account is gone" do
      post "/actors/0/inbox", headers
      expect(response.status_code).to eq(410)
    end

    it "returns 503 if the server is shutting down" do
      Ktistec::Server.shutting_down = true
      post "/actors/#{actor.username}/inbox", headers, ""
      expect(response.status_code).to eq(503)
    end

    it "returns 400 if activity is blank" do
      post "/actors/#{actor.username}/inbox", headers, ""
      expect(JSON.parse(response.body)["msg"]).to eq("body is blank")
      expect(response.status_code).to eq(400)
    end

    context "given a body that is not JSON" do
      let(body) { %q({"type":) }

      it "rejects the body" do
        post "/actors/#{actor.username}/inbox", headers, body
        expect(JSON.parse(response.body)["msg"]).to eq("invalid json")
        expect(response.status_code).to eq(400)
      end
    end

    context "given a body that is not a JSON-LD object" do
      let(body) { %q([{"type":"Create"}]) }

      it "rejects the body" do
        post "/actors/#{actor.username}/inbox", headers, body
        expect(JSON.parse(response.body)["msg"]).to eq("invalid json-ld")
        expect(response.status_code).to eq(400)
      end
    end

    context "given a body that is not valid UTF-8" do
      let(body) { %Q({"a":"\xFF"}) }

      pre_condition { expect(body.valid_encoding?).to be_false }

      it "rejects the body" do
        post "/actors/#{actor.username}/inbox", headers, body
        expect(JSON.parse(response.body)["msg"]).to eq("invalid utf-8")
        expect(response.status_code).to eq(400)
      end
    end

    context "given a body that is not an activity" do
      let(body) { %q({"@context":"https://www.w3.org/ns/activitystreams","type":"Note","id":"https://remote/note"}) }

      it "rejects the body" do
        post "/actors/#{actor.username}/inbox", headers, body
        expect(JSON.parse(response.body)["msg"]).to eq("invalid json-ld")
        expect(response.status_code).to eq(400)
      end
    end

    it "returns 400 if activity can't be verified" do
      post "/actors/#{actor.username}/inbox", headers, activity.to_json_ld
      expect(JSON.parse(response.body)["msg"]).to eq("can't be verified")
      expect(response.status_code).to eq(400)
    end

    it "returns 502 if the fetch of the activity fails transiently" do
      activity.iri = "https://remote/activities/timeout-error"
      post "/actors/#{actor.username}/inbox", headers, activity.to_json_ld
      expect(JSON.parse(response.body)["msg"]).to eq("can't be verified")
      expect(response.status_code).to eq(502)
    end

    it "does not retrieve the actor if activity can't be verified" do
      activity.actor_iri = "https://remote/actors/#{random_string}"
      post "/actors/#{actor.username}/inbox", headers, activity.to_json_ld
      expect(HTTP::Client.requests).not_to have("GET #{activity.actor_iri}")
      expect(response.status_code).to eq(400)
    end

    context "when the time budget is exhausted" do
      around_each do |proc|
        previous = InboxesController.max_inbox_fetch_time
        InboxesController.max_inbox_fetch_time = 0.seconds
        begin
          proc.call
        ensure
          InboxesController.max_inbox_fetch_time = previous
        end
      end

      context "and the failure is during verification" do
        it "returns 502" do
          post "/actors/#{actor.username}/inbox", headers, activity.to_json_ld
          expect(JSON.parse(response.body)["msg"]).to eq("can't be verified")
          expect(response.status_code).to eq(502)
        end

        it "makes no request" do
          expect { post "/actors/#{actor.username}/inbox", headers, activity.to_json_ld }
            .not_to change { HTTP::Client.requests.size }
        end
      end

      context "and the failure is during dispatch" do
        # the signature verifies without a fetch. the activity type is arbitrary.

        let_build(:announce, actor: other, object: nil, to: [actor.iri])
        let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", announce.to_json_ld(true), "application/json") }

        before_each { announce.object_iri = "https://remote/objects/object" }

        it "returns 502" do
          post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true)
          expect(JSON.parse(response.body)["msg"]).to eq("object not present")
          expect(response.status_code).to eq(502)
        end

        it "makes no request" do
          expect { post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true) }
            .not_to change { HTTP::Client.requests.size }
        end
      end
    end

    context "when the activity is already in an inbox" do
      let_create!(:create)

      before_each { put_in_inbox(actor, create) }

      it "returns 200" do
        post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(recursive: true)
        expect(response.status_code).to eq(200)
      end

      it "makes no request" do
        expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(recursive: true) }
          .not_to change { HTTP::Client.requests.size }
      end

      context "and it is also in another inbox" do
        let!(another) { register.actor }

        before_each { put_in_inbox(another, create) }

        it "returns 200" do
          post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(recursive: true)
          expect(response.status_code).to eq(200)
        end
      end
    end

    it "returns 400 if activity is not supported" do
      HTTP::Client.activities << activity
      post "/actors/#{actor.username}/inbox", headers, activity.to_json_ld
      expect(JSON.parse(response.body)["msg"]).to eq("activity not supported")
      expect(response.status_code).to eq(400)
    end

    it "returns 400 if actor is not present" do
      activity.actor_iri = nil
      HTTP::Client.activities << activity
      post "/actors/#{actor.username}/inbox", headers, activity.to_json_ld
      expect(JSON.parse(response.body)["msg"]).to eq("actor not present")
      expect(response.status_code).to eq(400)
    end

    it "returns 502 if the fetch of the actor fails transiently" do
      activity.actor_iri = "https://remote/actors/timeout-error"
      HTTP::Client.activities << activity
      post "/actors/#{actor.username}/inbox", headers, activity.to_json_ld
      expect(JSON.parse(response.body)["msg"]).to eq("actor not present")
      expect(response.status_code).to eq(502)
    end

    context "given a Signature header" do
      let(key_id) { nil }

      let(headers) do
        HTTP::Headers{
          "Content-Type" => "application/json",
          "Signature"    => %Q|keyId="#{key_id}",headers="(request-target)",signature="bogus"|,
        }
      end

      # the fragment keyId names the actor
      context "with a fragment keyId naming an unreachable signer" do
        let(key_id) { "https://remote/actors/timeout-error#main-key" }

        it "returns 502" do
          post "/actors/#{actor.username}/inbox", headers, activity.to_json_ld
          expect(JSON.parse(response.body)["msg"]).to eq("can't be verified")
          expect(response.status_code).to eq(502)
        end
      end

      # a path keyId names a key document
      context "with a path keyId naming an unreachable key" do
        let(key_id) { "https://remote/keys/timeout-error" }

        it "returns 502" do
          post "/actors/#{actor.username}/inbox", headers, activity.to_json_ld
          expect(JSON.parse(response.body)["msg"]).to eq("can't be verified")
          expect(response.status_code).to eq(502)
        end
      end
    end

    # pins the transient/permanent reset behavior at the
    # verification/dispatch boundary. a like is arbitrary -- we just
    # need an activity with no object.
    context "given a transient verification failure and a permanent dispatch rejection" do
      let_build(:like, named: :activity, actor: other, object: nil)

      let(headers) do
        HTTP::Headers{
          "Content-Type" => "application/json",
          "Signature"    => %q|keyId="https://remote/keys/timeout-error",headers="(request-target)",signature="bogus"|,
        }
      end

      before_each { HTTP::Client.activities << activity }

      it "returns 400" do
        post "/actors/#{actor.username}/inbox", headers, activity.to_json_ld
        expect(JSON.parse(response.body)["msg"]).to eq("object not present")
        expect(response.status_code).to eq(400)
      end
    end

    it "does not save the activity on failure" do
      expect { post "/actors/#{actor.username}/inbox", headers, activity.to_json_ld }
        .not_to change { ActivityPub::Activity.count }
      expect(response.status_code).not_to eq(200)
    end

    context "when unsigned" do
      let_build(:note, attributed_to: other)
      let_build(:create, named: :activity, actor: other, object: note)

      before_each { HTTP::Client.activities << activity }

      let(json_ld) { activity.to_json_ld }

      it "retrieves the activity from the origin" do
        post "/actors/#{actor.username}/inbox", headers, json_ld
        expect(HTTP::Client.requests).to have("GET #{activity.iri}")
      end

      it "signs the retrieval with the account in the path" do
        post "/actors/#{actor.username}/inbox", headers, json_ld
        expect(HTTP::Client.last?.not_nil!.headers["Signature"]).to contain(%Q|keyId="#{actor.iri}#main-key"|)
      end

      it "does not retrieve the actor from the origin" do
        post "/actors/#{actor.username}/inbox", headers, json_ld
        expect(HTTP::Client.requests).not_to have("GET #{other.iri}")
      end

      it "saves the activity" do
        expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
          .to change { ActivityPub::Activity.count }.by(1)
      end

      it "is successful" do
        post "/actors/#{actor.username}/inbox", headers, json_ld
        expect(response.status_code).to eq(200)
      end

      context "and the actor is not cached" do
        let_build(:actor, named: :other, with_keys: true)

        before_each { HTTP::Client.actors << other }

        it "retrieves the actor from the origin" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(HTTP::Client.requests).to have("GET #{other.iri}")
        end

        it "saves the actor" do
          expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
            .to change { ActivityPub::Actor.count }.by(1)
        end

        it "saves the actor's public key" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(ActivityPub::Actor.find(other.iri).pem_public_key).not_to be_nil
        end

        it "is successful" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(response.status_code).to eq(200)
        end

        context "and the actor is embedded in the activity" do
          let(json_ld) { activity.to_json_ld(recursive: true) }

          pre_condition { expect(JSON.parse(json_ld).dig("actor", "id")).to eq(other.iri) }

          it "retrieves the actor from the origin" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(HTTP::Client.requests).to have("GET #{other.iri}")
          end

          it "saves the actor" do
            expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
              .to change { ActivityPub::Actor.count }.by(1)
          end

          it "saves the actor's public key" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(ActivityPub::Actor.find(other.iri).pem_public_key).not_to be_nil
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(response.status_code).to eq(200)
          end
        end

        context "and the actor is referenced by the activity" do
          let(json_ld) { activity.to_json_ld(recursive: false) }

          pre_condition { expect(JSON.parse(json_ld).dig("actor")).to eq(other.iri) }

          it "retrieves the actor from the origin" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(HTTP::Client.requests).to have("GET #{other.iri}")
          end

          it "saves the actor" do
            expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
              .to change { ActivityPub::Actor.count }.by(1)
          end

          it "saves the actor's public key" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(ActivityPub::Actor.find(other.iri).pem_public_key).not_to be_nil
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(response.status_code).to eq(200)
          end
        end
      end
    end

    context "when signed" do
      let_build(:note, attributed_to: other)
      let_build(:create, named: :activity, actor: other, object: note)

      before_each { HTTP::Client.objects << note }

      let(json_ld) { activity.to_json_ld }

      let(headers) { Ktistec::Signature.sign(other, actor.inbox.not_nil!, json_ld, "application/json") }

      context "and an actor claims a verifiable handle" do
        # un-saved, so the inbox dereferences it (rather than using a
        # cached instance) and thus runs `verify_handle!`.
        let_build(:actor, named: :other, with_keys: true)

        let(claimed) { "#{other.username}@remote" }

        before_each { HTTP::Client.cache[other.iri] = actor_claiming_handle(other, claimed).to_json }

        it "verifies and stores the handle" do
          expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
            .to change { ActivityPub::Actor.find?(other.iri).try(&.verified_handle) }
              .from(nil).to(claimed)
        end
      end

      it "does not retrieve the activity from the origin" do
        post "/actors/#{actor.username}/inbox", headers, json_ld
        expect(HTTP::Client.requests).not_to have("GET #{activity.iri}")
      end

      it "does not retrieve the actor from the origin" do
        post "/actors/#{actor.username}/inbox", headers, json_ld
        expect(HTTP::Client.requests).not_to have("GET #{other.iri}")
      end

      context "and the signature is RFC 9421" do
        let(headers) { Ktistec::Signature::RFC9421.sign(other, actor.inbox.not_nil!, json_ld, "application/json") }

        it "does not retrieve the activity from the origin" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(HTTP::Client.requests).not_to have("GET #{activity.iri}")
        end
      end

      it "saves the activity" do
        expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
          .to change { ActivityPub::Activity.count }.by(1)
      end

      it "is successful" do
        post "/actors/#{actor.username}/inbox", headers, json_ld
        expect(response.status_code).to eq(200)
      end

      context "and the actor is not cached" do
        let_build(:actor, named: :other, with_keys: true)

        before_each { HTTP::Client.actors << other }

        it "retrieves the actor from the origin" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(HTTP::Client.requests).to have("GET #{other.iri}")
        end

        it "saves the actor" do
          expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
            .to change { ActivityPub::Actor.count }.by(1)
        end

        it "saves the actor's public key" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(ActivityPub::Actor.find(other.iri).pem_public_key).not_to be_nil
        end

        it "is successful" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(response.status_code).to eq(200)
        end

        context "and the actor is embedded in the activity" do
          let(json_ld) { activity.to_json_ld(recursive: true) }

          pre_condition { expect(JSON.parse(json_ld).dig("actor", "id")).to eq(other.iri) }

          it "retrieves the remote actor from the origin" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(HTTP::Client.requests).to have("GET #{other.iri}")
          end

          it "saves the actor" do
            expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
              .to change { ActivityPub::Actor.count }.by(1)
          end

          it "saves the actor's public key" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(ActivityPub::Actor.find(other.iri).pem_public_key).not_to be_nil
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(response.status_code).to eq(200)
          end
        end

        context "and the actor is referenced by the activity" do
          let(json_ld) { activity.to_json_ld(recursive: false) }

          pre_condition { expect(JSON.parse(json_ld).dig("actor")).to eq(other.iri) }

          it "retrieves the remote actor from the origin" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(HTTP::Client.requests).to have("GET #{other.iri}")
          end

          it "saves the actor" do
            expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
              .to change { ActivityPub::Actor.count }.by(1)
          end

          it "saves the actor's public key" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(ActivityPub::Actor.find(other.iri).pem_public_key).not_to be_nil
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(response.status_code).to eq(200)
          end
        end
      end

      context "and the actor is cached" do
        pre_condition { expect(other.new_record?).to be_false }

        before_each { HTTP::Client.actors << other }

        context "but doesn't have a public key" do
          before_each { other.dup.assign(pem_public_key: nil).save }

          it "retrieves the actor from the origin" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(HTTP::Client.requests).to have("GET #{other.iri}")
          end

          it "updates the actor's public key" do
            expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
              .to change { other.reload!.pem_public_key }
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(response.status_code).to eq(200)
          end

          context "and the origin serves a key that doesn't verify" do
            before_each { HTTP::Client.actors << other.dup.assign(pem_public_key: "") }

            it "retrieves the actor from the origin only once" do
              post "/actors/#{actor.username}/inbox", headers, json_ld
              expect(HTTP::Client.requests.count { |request| request === "GET #{other.iri}" }).to eq(1)
            end
          end
        end

        context "but the public key is stale" do
          before_each { other.dup.assign(pem_public_key: "").save }

          before_each do
            # surgically remove only the note so that the object
            # fetching fallback in the controller doesn't succeed
            HTTP::Client.objects.delete(note.iri)
          end

          it "retrieves the actor from the origin" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(HTTP::Client.requests).to have("GET #{other.iri}")
          end

          it "updates the actor's public key" do
            expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
              .to change { other.reload!.pem_public_key }
          end

          it "does not retrieve the activity from the origin" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(HTTP::Client.requests).not_to have("GET #{activity.iri}")
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(response.status_code).to eq(200)
          end

          context "and the origin serves a replacement key" do
            before_each { HTTP::Client.actors << other.dup.assign(pem_public_key: OpenSSL::RSA.generate(512, 17).public_key.to_pem) }

            it "returns 400" do
              post "/actors/#{actor.username}/inbox", headers, json_ld
              expect(response.status_code).to eq(400)
            end
          end

          context "and the actor's origin is unreachable" do
            let_create(:actor, named: :other, iri: "https://remote/timeout-error", with_keys: true)

            it "returns 502" do
              post "/actors/#{actor.username}/inbox", headers, json_ld
              expect(response.status_code).to eq(502)
            end
          end
        end
      end

      context "and the actor is impersonated" do
        let_create(:actor, named: :impersonator, with_keys: true)

        let(headers) { Ktistec::Signature.sign(impersonator, actor.inbox.not_nil!, json_ld, "application/json") }

        before_each { HTTP::Client.activities << activity }

        it "retrieves the activity from the origin" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(HTTP::Client.requests).to have("GET #{activity.iri}")
        end

        it "is successful" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(response.status_code).to eq(200)
        end
      end

      context "and the signature header is malformed" do
        before_each { HTTP::Client.activities << activity }

        let(headers) do
          HTTP::Headers{
            "Content-Type" => "application/json",
            "Signature"    => "bogus",
          }
        end

        it "retrieves the activity from the origin" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(HTTP::Client.requests).to have("GET #{activity.iri}")
        end

        it "is successful" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(response.status_code).to eq(200)
        end
      end

      context "given a GoToSocial-style path keyId" do
        let(key_id) { "#{other.iri}/main-key" }

        # GoToSocial returns an actor stub with nested `publicKey`
        # see: https://docs.gotosocial.org/en/v0.21.2/federation/http_signatures/#quirks
        let(key_document) do
          {
            "@context" => [
              "https://w3id.org/security/v1",
              "https://www.w3.org/ns/activitystreams",
            ],
            "id"        => other.iri,
            "type"      => "Person",
            "publicKey" => {
              "id"           => key_id,
              "owner"        => other.iri,
              "publicKeyPem" => other.pem_public_key,
            },
          }.to_json
        end

        let(headers) do
          Ktistec::Signature.sign(other, actor.inbox.not_nil!, json_ld, "application/json").tap do |hdrs|
            hdrs["Signature"] = hdrs["Signature"].gsub(/keyId="[^"]*"/, %Q<keyId="#{key_id}">)
          end
        end

        before_each do
          HTTP::Client.cache[key_id] = key_document
          HTTP::Client.activities << activity
        end

        it "retrieves the key document" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(HTTP::Client.requests).to have("GET #{key_id}")
        end

        it "does not retrieve the activity from the origin" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(HTTP::Client.requests).not_to have("GET #{activity.iri}")
        end

        it "is successful" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(response.status_code).to eq(200)
        end

        context "and the actor is impersonated" do
          let_create(:actor, named: :impersonated, with_keys: true)

          let(key_document) do
            {
              "@context"  => ["https://w3id.org/security/v1", "https://www.w3.org/ns/activitystreams"],
              "id"        => impersonated.iri,
              "type"      => "Person",
              "publicKey" => {
                "id"           => key_id,
                "owner"        => impersonated.iri,
                "publicKeyPem" => impersonated.pem_public_key,
              },
            }.to_json
          end

          it "retrieves the activity from the origin" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(HTTP::Client.requests).to have("GET #{activity.iri}")
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(response.status_code).to eq(200)
          end
        end

        context "and the resolved key id does not match the keyId" do
          let(key_document) do
            {
              "@context"  => ["https://w3id.org/security/v1", "https://www.w3.org/ns/activitystreams"],
              "id"        => other.iri,
              "type"      => "Person",
              "publicKey" => {
                "id"           => "#{other.iri}/wrong-key",
                "owner"        => other.iri,
                "publicKeyPem" => other.pem_public_key,
              },
            }.to_json
          end

          it "retrieves the activity from the origin" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(HTTP::Client.requests).to have("GET #{activity.iri}")
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(response.status_code).to eq(200)
          end
        end

        context "and the publicKey is missing" do
          let(key_document) do
            {
              "@context" => ["https://w3id.org/security/v1", "https://www.w3.org/ns/activitystreams"],
              "id"       => other.iri,
              "type"     => "Person",
            }.to_json
          end

          it "retrieves the activity from the origin" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(HTTP::Client.requests).to have("GET #{activity.iri}")
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(response.status_code).to eq(200)
          end
        end

        context "and fetching the key document fails" do
          let(key_id) { "https://remote/returns-500/main-key" }

          it "retrieves the activity from the origin" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(HTTP::Client.requests).to have("GET #{activity.iri}")
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(response.status_code).to eq(200)
          end
        end
      end

      context "given a path keyId" do
        let(key_id) { "#{other.iri}/main-key" }

        let(key_document) do
          {
            "@context"     => "https://w3id.org/security/v1",
            "id"           => key_id,
            "owner"        => other.iri,
            "publicKeyPem" => other.pem_public_key,
          }.to_json
        end

        let(headers) do
          Ktistec::Signature.sign(other, actor.inbox.not_nil!, json_ld, "application/json").tap do |hdrs|
            hdrs["Signature"] = hdrs["Signature"].gsub(/keyId="[^"]*"/, %Q<keyId="#{key_id}">)
          end
        end

        before_each do
          HTTP::Client.cache[key_id] = key_document
          HTTP::Client.activities << activity
        end

        it "retrieves the key document" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(HTTP::Client.requests).to have("GET #{key_id}")
        end

        it "does not retrieve the activity from the origin" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(HTTP::Client.requests).not_to have("GET #{activity.iri}")
        end

        it "is successful" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(response.status_code).to eq(200)
        end

        context "and the actor is impersonated" do
          let_create(:actor, named: :impersonated, with_keys: true)

          let(key_document) do
            {
              "@context"     => "https://w3id.org/security/v1",
              "id"           => key_id,
              "owner"        => impersonated.iri,
              "publicKeyPem" => impersonated.pem_public_key,
            }.to_json
          end

          it "retrieves the activity from the origin" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(HTTP::Client.requests).to have("GET #{activity.iri}")
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(response.status_code).to eq(200)
          end
        end

        context "and the key document claims an owner on another origin" do
          let_create(:actor, named: :impersonator, with_keys: true,
            iri: "https://elsewhere.test/actors/#{random_string}")

          let(key_id) { "#{impersonator.iri}/main-key" }

          let(key_document) do
            {
              "@context"     => "https://w3id.org/security/v1",
              "id"           => key_id,
              "owner"        => other.iri,
              "publicKeyPem" => impersonator.pem_public_key,
            }.to_json
          end

          let(headers) do
            Ktistec::Signature.sign(impersonator, actor.inbox.not_nil!, json_ld, "application/json").tap do |hdrs|
              hdrs["Signature"] = hdrs["Signature"].gsub(/keyId="[^"]*"/, %Q<keyId="#{key_id}">)
            end
          end

          before_each do
            HTTP::Client.activities.delete(activity.iri)
            HTTP::Client.objects.delete(note.iri)
          end

          it "retrieves the activity from the origin" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(HTTP::Client.requests).to have("GET #{activity.iri}")
          end

          it "does not save the activity" do
            expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
              .not_to change { ActivityPub::Activity.count }
          end

          it "returns 400" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(response.status_code).to eq(400)
          end
        end

        context "and the key document is served from another origin" do
          let_create(:actor, named: :impersonator, with_keys: true,
            iri: "https://elsewhere.test/actors/#{random_string}")

          let(key_document) do
            {
              "@context"     => "https://w3id.org/security/v1",
              "id"           => key_id,
              "owner"        => other.iri,
              "publicKeyPem" => impersonator.pem_public_key,
            }.to_json
          end

          let(headers) do
            Ktistec::Signature.sign(impersonator, actor.inbox.not_nil!, json_ld, "application/json").tap do |hdrs|
              hdrs["Signature"] = hdrs["Signature"].gsub(/keyId="[^"]*"/, %Q<keyId="#{key_id}">)
            end
          end

          before_each do
            HTTP::Client.cache.set_response(
              key_id,
              HTTP::Client::Response.new(301, headers: HTTP::Headers{"Location" => "https://elsewhere.test/keys/main-key"}),
            )
            HTTP::Client.cache["https://elsewhere.test/keys/main-key"] = key_document
            HTTP::Client.activities.delete(activity.iri)
            HTTP::Client.objects.delete(note.iri)
          end

          it "retrieves the activity from the origin" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(HTTP::Client.requests).to have("GET #{activity.iri}")
          end

          it "does not save the activity" do
            expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
              .not_to change { ActivityPub::Activity.count }
          end

          it "returns 400" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(response.status_code).to eq(400)
          end
        end

        context "and the resolved key id does not match the keyId" do
          let(key_document) do
            {
              "@context"     => "https://w3id.org/security/v1",
              "id"           => "#{other.iri}/wrong-key",
              "owner"        => other.iri,
              "publicKeyPem" => other.pem_public_key,
            }.to_json
          end

          it "retrieves the activity from the origin" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(HTTP::Client.requests).to have("GET #{activity.iri}")
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(response.status_code).to eq(200)
          end
        end
      end
    end

    # the gate runs before the per-type dispatch, so the activity type is immaterial.

    context "given an activity whose id is not on the actor's host" do
      let_create!(:object, attributed_to: actor)
      let_build(:like, actor: other, object: object, iri: "https://elsewhere.test/activities/#{random_string}")

      let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", like.to_json_ld(true), "application/json") }

      it "returns 400" do
        post "/actors/#{actor.username}/inbox", headers, like.to_json_ld(true)
        expect(response.status_code).to eq(400)
      end

      it "does not save the activity" do
        expect { post "/actors/#{actor.username}/inbox", headers, like.to_json_ld(true) }
          .not_to change { ActivityPub::Activity.count }
      end
    end

    context "given an activity whose id is on the actor's host but another scheme" do
      let_create!(:object, attributed_to: actor)
      let_build(:like, actor: other, object: object, iri: "http://remote/activities/#{random_string}")

      let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", like.to_json_ld(true), "application/json") }

      it "returns 400" do
        post "/actors/#{actor.username}/inbox", headers, like.to_json_ld(true)
        expect(response.status_code).to eq(400)
      end

      it "does not save the activity" do
        expect { post "/actors/#{actor.username}/inbox", headers, like.to_json_ld(true) }
          .not_to change { ActivityPub::Activity.count }
      end
    end

    context "given a local post" do
      let_create(:object, attributed_to: actor)

      context "and a Create attributed to its author" do
        let_build(:create, actor: actor, object: object)

        it "does not save the activity" do
          expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
            .not_to change { ActivityPub::Activity.count }
        end

        it "is successful" do
          post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
          expect(response.status_code).to eq(200)
        end

        it "logs a warning" do
          entries = capture_log("inbox") { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
          expect(entries.select(&.severity.warn?).map(&.message)).to have(/\] unknown local activity/)
        end
      end

      context "and an Update attributed to its author" do
        let_build(:update, actor: actor, object: object)

        it "does not save the activity" do
          expect { post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true) }
            .not_to change { ActivityPub::Activity.count }
        end

        it "is successful" do
          post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true)
          expect(response.status_code).to eq(200)
        end

        it "logs a warning" do
          entries = capture_log("inbox") { post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true) }
          expect(entries.select(&.severity.warn?).map(&.message)).to have(/\] unknown local activity/)
        end
      end

      context "and a Create we sent" do
        let_create(:create, actor: actor, object: object)

        it "logs a trace" do
          entries = capture_log("inbox") { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
          expect(entries.select(&.severity.trace?).map(&.message)).to have(/\] known local activity/)
        end
      end

      context "and an Update we sent" do
        let_create(:update, actor: actor, object: object)

        it "logs a trace" do
          entries = capture_log("inbox") { post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true) }
          expect(entries.select(&.severity.trace?).map(&.message)).to have(/\] known local activity/)
        end
      end
    end

    context "when the other actor is down" do
      let_build(:activity, actor: other, to: [actor.iri])

      let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", activity.to_json_ld(true), "application/json") }

      before_each { other.down! }

      it "marks the actor as up" do
        expect { post "/actors/#{actor.username}/inbox", headers, activity.to_json_ld(true) }
          .to change { other.reload!.up? }.to(true)
      end

      context "and the request is signed by that actor but the activity is by another" do
        let_create(:actor, named: :author)
        let_build(:activity, named: :forwarded, actor: author)

        let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", forwarded.to_json_ld(true), "application/json") }

        it "marks the actor as up" do
          expect { post "/actors/#{actor.username}/inbox", headers, forwarded.to_json_ld(true) }
            .to change { other.reload!.up? }.to(true)
        end
      end

      context "and the request is unsigned" do
        let(headers) { HTTP::Headers{"Content-Type" => "application/json"} }

        context "and is an activity we never sent, with an id on our origin, attributed to that actor" do
          let_build(:activity, named: :forged, actor: other, iri: "https://test.test/activities/#{random_string}")

          it "does not save the activity" do
            expect { post "/actors/#{actor.username}/inbox", headers, forged.to_json_ld(true) }
              .not_to change { ActivityPub::Activity.count }
          end

          it "does not mark the actor as up" do
            expect { post "/actors/#{actor.username}/inbox", headers, forged.to_json_ld(true) }
              .not_to change { other.reload!.up? }
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, forged.to_json_ld(true)
            expect(response.status_code).to eq(200)
          end
        end

        context "and is an activity we sent but is re-attributed to that actor" do
          let_create(:activity, named: :sent, actor: actor)

          let(replayed) { JSON.parse(sent.to_json_ld).as_h.merge({"actor" => JSON::Any.new(other.iri)}).to_json }

          it "does not mark the actor as up" do
            expect { post "/actors/#{actor.username}/inbox", headers, replayed }
              .not_to change { other.reload!.up? }
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, replayed
            expect(response.status_code).to eq(200)
          end
        end

        context "and the activity names another actor but the source at its origin names that actor" do
          let_build(:activity, named: :fetched, actor: other)
          let_create(:actor, named: :another)

          let(misattributed) { JSON.parse(fetched.to_json_ld).as_h.merge({"actor" => JSON::Any.new(another.iri)}).to_json }

          before_each do
            another.down!
            HTTP::Client.activities << fetched
          end

          it "marks the that actor as up" do
            expect { post "/actors/#{actor.username}/inbox", headers, misattributed }
              .to change { other.reload!.up? }.to(true)
          end

          it "does not mark the actor the activity names as up" do
            expect { post "/actors/#{actor.username}/inbox", headers, misattributed }
              .not_to change { another.reload!.up? }
          end
        end

        context "and the activity names that actor but it cannot be verified at its origin" do
          let_create(:actor, named: :author, iri: "https://elsewhere/actors/author")
          let_build(:note, attributed_to: author, iri: "https://elsewhere/objects/note")

          let_build(:create, actor: other, object: note, iri: "https://remote/activities/returns-404")

          before_each { HTTP::Client.objects << note }

          it "rejects the activity" do
            post "/actors/#{actor.username}/inbox", headers, create.to_json_ld
            expect(JSON.parse(response.body)["msg"]).to eq("object not attributed to actor")
          end

          it "does not mark the actor as up" do
            expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld }
              .not_to change { other.reload!.up? }
          end
        end

        context "and is an activity by that actor we already hold" do
          let_create(:activity, named: :held, actor: other)

          it "does not mark the actor as up" do
            expect { post "/actors/#{actor.username}/inbox", headers, held.to_json_ld(true) }
              .not_to change { other.reload!.up? }
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, held.to_json_ld(true)
            expect(response.status_code).to eq(200)
          end
        end
      end
    end

    alias Notification = Relationship::Content::Notification
    alias Timeline = Relationship::Content::Timeline

    context "on announce" do
      let_build(:note, attributed_to: other)
      let_build(:announce, actor: other, object: nil, to: [actor.iri])

      let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", announce.to_json_ld(true), "application/json") }

      before_each { HTTP::Client.objects << note }

      it "returns 400 if no object is included" do
        post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true)
        expect(response.status_code).to eq(400)
      end

      it "returns 502 if the fetch of the object fails transiently" do
        announce.object_iri = "https://remote/objects/timeout-error"
        post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true)
        expect(JSON.parse(response.body)["msg"]).to eq("object not present")
        expect(response.status_code).to eq(502)
      end

      it "fetches the object if embedded" do
        announce.object = note
        post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true)
        expect(HTTP::Client.requests).to have("GET #{note.iri}")
      end

      it "fetches object if remote" do
        announce.object_iri = note.iri
        HTTP::Client.objects << note
        post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true)
        expect(HTTP::Client.last?).to match("GET #{note.iri}")
      end

      it "does not overwrite the cached object" do
        note.assign(content: "cached").save
        announce.object = note.dup.assign(content: "embedded")
        post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true)
        expect(response.status_code).to eq(200)
        expect(ActivityPub::Object.find(note.iri).content).to eq("cached")
      end

      it "fetches the attributed to actor" do
        announce.object = note
        note.attributed_to_iri = "https://remote/actors/123"
        HTTP::Client.objects << note
        post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true)
        expect(HTTP::Client.last?).to match("GET https://remote/actors/123")
      end

      it "returns 502 if the fetch of the attributed to actor fails transiently" do
        announce.object = note
        note.attributed_to_iri = "https://remote/actors/timeout-error"
        HTTP::Client.objects << note
        post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true)
        expect(JSON.parse(response.body)["msg"]).to eq("object attribution not present")
        expect(response.status_code).to eq(502)
      end

      it "saves the object" do
        announce.object = note
        expect { post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true) }
          .to change { ActivityPub::Object.count(iri: note.iri) }.by(1)
      end

      context "and the object is attributed to an actor on another origin" do
        let_create(:actor, named: :victim, iri: "https://victim/actors/#{random_string}")
        let_build(:note, iri: "https://remote/objects/#{random_string}", attributed_to: victim)

        before_each { announce.object_iri = note.iri }

        it "returns 400" do
          post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true)
          expect(response.status_code).to eq(400)
        end

        it "fetches the object" do
          post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true)
          expect(HTTP::Client.requests).to have("GET #{note.iri}")
        end

        it "does not save the object" do
          post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true)
          expect(ActivityPub::Object.count(iri: note.iri)).to eq(0)
        end
      end

      it "puts the activity in the actor's inbox" do
        announce.object = note
        expect { post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true) }
          .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
      end

      context "and the object is the account's own post" do
        let_create(:note, attributed_to: actor)

        it "puts the activity in the actor's notifications" do
          announce.object = note
          expect { post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true) }
            .to change { Notification.count(from_iri: actor.iri) }.by(1)
        end
      end

      it "puts the object in the actor's timeline" do
        announce.object = note
        expect { post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true) }
          .to change { Timeline.count(from_iri: actor.iri) }.by(1)
      end

      context "and the object's already in the timeline" do
        let_create!(:timeline_announce, owner: actor, object: note)

        it "does not put the object in the actor's timeline" do
          announce.object = note
          expect { post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true) }
            .not_to change { Timeline.count(from_iri: actor.iri) }
        end
      end

      context "and the object's a reply" do
        let_build(:object, named: parent)

        before_each do
          note.assign(in_reply_to: parent).save
        end

        it "puts the object in the actor's timeline" do
          announce.object = note
          expect { post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true) }
            .to change { Timeline.count(from_iri: actor.iri) }.by(1)
        end
      end

      context "and the activity is addressed to the other's followers" do
        before_each do
          other.assign(followers: "#{other.iri}/followers").save
          announce.assign(to: ["#{other.iri}/followers"])
        end

        it "does not put the activity in the actor's inbox" do
          announce.object = note
          expect { post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true) }
            .not_to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }
        end

        it "is successful" do
          announce.object = note
          post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true)
          expect(response.status_code).to eq(200)
        end

        context "and the actor follows other" do
          before_each do
            actor.follow(other, confirmed: true).save
          end

          it "puts the activity in the actor's inbox" do
            announce.object = note
            expect { post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true) }
              .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
          end
        end
      end

      context "and the activity is addressed to the public collection" do
        before_each do
          announce.assign(to: [PUBLIC])
        end

        it "does not put the activity in the actor's inbox" do
          announce.object = note
          expect { post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true) }
            .not_to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }
        end

        it "is successful" do
          announce.object = note
          post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true)
          expect(response.status_code).to eq(200)
        end

        context "and the actor follows other" do
          before_each do
            actor.follow(other, confirmed: true).save
          end

          it "puts the activity in the actor's inbox" do
            announce.object = note
            expect { post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true) }
              .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
          end
        end
      end

      it "is successful" do
        announce.object = note
        post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true)
        expect(response.status_code).to eq(200)
      end
    end

    context "on like" do
      let_build(:note, attributed_to: other)
      let_build(:like, actor: other, object: nil, to: [actor.iri])

      let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", like.to_json_ld(true), "application/json") }

      before_each { HTTP::Client.objects << note }

      it "returns 400 if no object is included" do
        post "/actors/#{actor.username}/inbox", headers, like.to_json_ld(true)
        expect(response.status_code).to eq(400)
      end

      it "returns 502 if the fetch of the object fails transiently" do
        like.object_iri = "https://remote/objects/timeout-error"
        post "/actors/#{actor.username}/inbox", headers, like.to_json_ld(true)
        expect(JSON.parse(response.body)["msg"]).to eq("object not present")
        expect(response.status_code).to eq(502)
      end

      it "fetches the object if embedded" do
        like.object = note
        post "/actors/#{actor.username}/inbox", headers, like.to_json_ld(true)
        expect(HTTP::Client.requests).to have("GET #{note.iri}")
      end

      it "fetches object if remote" do
        like.object_iri = note.iri
        HTTP::Client.objects << note
        post "/actors/#{actor.username}/inbox", headers, like.to_json_ld(true)
        expect(HTTP::Client.last?).to match("GET #{note.iri}")
      end

      it "does not overwrite the cached object" do
        note.assign(content: "cached").save
        like.object = note.dup.assign(content: "embedded")
        post "/actors/#{actor.username}/inbox", headers, like.to_json_ld(true)
        expect(response.status_code).to eq(200)
        expect(ActivityPub::Object.find(note.iri).content).to eq("cached")
      end

      it "fetches the attributed to actor" do
        like.object = note
        note.attributed_to_iri = "https://remote/actors/123"
        HTTP::Client.objects << note
        post "/actors/#{actor.username}/inbox", headers, like.to_json_ld(true)
        expect(HTTP::Client.last?).to match("GET https://remote/actors/123")
      end

      it "returns 502 if the fetch of the attributed to actor fails transiently" do
        like.object = note
        note.attributed_to_iri = "https://remote/actors/timeout-error"
        HTTP::Client.objects << note
        post "/actors/#{actor.username}/inbox", headers, like.to_json_ld(true)
        expect(JSON.parse(response.body)["msg"]).to eq("object attribution not present")
        expect(response.status_code).to eq(502)
      end

      it "saves the object" do
        like.object = note
        expect { post "/actors/#{actor.username}/inbox", headers, like.to_json_ld(true) }
          .to change { ActivityPub::Object.count(iri: note.iri) }.by(1)
      end

      it "puts the activity in the actor's inbox" do
        like.object = note
        expect { post "/actors/#{actor.username}/inbox", headers, like.to_json_ld(true) }
          .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
      end

      context "and the object is the account's own post" do
        let_create(:note, attributed_to: actor)

        it "puts the activity in the actor's notifications" do
          like.object = note
          expect { post "/actors/#{actor.username}/inbox", headers, like.to_json_ld(true) }
            .to change { Notification.count(from_iri: actor.iri) }.by(1)
        end
      end

      it "does not put the object in the actor's timeline" do
        like.object = note
        expect { post "/actors/#{actor.username}/inbox", headers, like.to_json_ld(true) }
          .not_to change { Timeline.count(from_iri: actor.iri) }
      end

      it "is successful" do
        like.object = note
        post "/actors/#{actor.username}/inbox", headers, like.to_json_ld(true)
        expect(response.status_code).to eq(200)
      end
    end

    context "on dislike" do
      let_build(:note, attributed_to: other)
      let_build(:dislike, actor: other, object: nil, to: [actor.iri])

      let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", dislike.to_json_ld(true), "application/json") }

      before_each { HTTP::Client.objects << note }

      it "returns 400 if no object is included" do
        post "/actors/#{actor.username}/inbox", headers, dislike.to_json_ld(true)
        expect(response.status_code).to eq(400)
      end

      it "returns 502 if the fetch of the object fails transiently" do
        dislike.object_iri = "https://remote/objects/timeout-error"
        post "/actors/#{actor.username}/inbox", headers, dislike.to_json_ld(true)
        expect(JSON.parse(response.body)["msg"]).to eq("object not present")
        expect(response.status_code).to eq(502)
      end

      it "fetches the object if embedded" do
        dislike.object = note
        post "/actors/#{actor.username}/inbox", headers, dislike.to_json_ld(true)
        expect(HTTP::Client.requests).to have("GET #{note.iri}")
      end

      it "fetches object if remote" do
        dislike.object_iri = note.iri
        HTTP::Client.objects << note
        post "/actors/#{actor.username}/inbox", headers, dislike.to_json_ld(true)
        expect(HTTP::Client.last?).to match("GET #{note.iri}")
      end

      it "does not overwrite the cached object" do
        note.assign(content: "cached").save
        dislike.object = note.dup.assign(content: "embedded")
        post "/actors/#{actor.username}/inbox", headers, dislike.to_json_ld(true)
        expect(response.status_code).to eq(200)
        expect(ActivityPub::Object.find(note.iri).content).to eq("cached")
      end

      it "fetches the attributed to actor" do
        dislike.object = note
        note.attributed_to_iri = "https://remote/actors/123"
        HTTP::Client.objects << note
        post "/actors/#{actor.username}/inbox", headers, dislike.to_json_ld(true)
        expect(HTTP::Client.last?).to match("GET https://remote/actors/123")
      end

      it "returns 502 if the fetch of the attributed to actor fails transiently" do
        dislike.object = note
        note.attributed_to_iri = "https://remote/actors/timeout-error"
        HTTP::Client.objects << note
        post "/actors/#{actor.username}/inbox", headers, dislike.to_json_ld(true)
        expect(JSON.parse(response.body)["msg"]).to eq("object attribution not present")
        expect(response.status_code).to eq(502)
      end

      it "saves the object" do
        dislike.object = note
        expect { post "/actors/#{actor.username}/inbox", headers, dislike.to_json_ld(true) }
          .to change { ActivityPub::Object.count(iri: note.iri) }.by(1)
      end

      it "puts the activity in the actor's inbox" do
        dislike.object = note
        expect { post "/actors/#{actor.username}/inbox", headers, dislike.to_json_ld(true) }
          .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
      end

      context "and the object is the account's own post" do
        let_create(:note, attributed_to: actor)

        it "puts the activity in the actor's notifications" do
          dislike.object = note
          expect { post "/actors/#{actor.username}/inbox", headers, dislike.to_json_ld(true) }
            .to change { Notification.count(from_iri: actor.iri) }.by(1)
        end
      end

      it "does not put the object in the actor's timeline" do
        dislike.object = note
        expect { post "/actors/#{actor.username}/inbox", headers, dislike.to_json_ld(true) }
          .not_to change { Timeline.count(from_iri: actor.iri) }
      end

      it "is successful" do
        dislike.object = note
        post "/actors/#{actor.username}/inbox", headers, dislike.to_json_ld(true)
        expect(response.status_code).to eq(200)
      end
    end

    context "on create" do
      let_build(:note, attributed_to: other)
      let_build(:create, actor: other, object: nil, to: [actor.iri])

      let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", create.to_json_ld(true), "application/json") }

      # it's a create so the note doesn't exist
      before_each { HTTP::Client.objects << note.assign(content: "content") }

      it "returns 400 if no object is included" do
        post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
        expect(response.status_code).to eq(400)
      end

      context "and the object is attributed to an actor on another origin" do
        let_create(:actor, named: :victim, iri: "https://victim/actors/#{random_string}")

        before_each { create.object = note.assign(attributed_to: victim) }

        pre_condition { expect(Ktistec::Util.same_origin?(victim.iri, note.iri)).to be_false }

        it "returns 400" do
          post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
          expect(JSON.parse(response.body)["msg"]).to eq("owner mismatch")
          expect(response.status_code).to eq(400)
        end
      end

      context "and the object is attributed to another actor on other's origin" do
        let_create(:actor, named: :third)

        before_each { create.object = note.assign(attributed_to: third) }

        pre_condition { expect(Ktistec::Util.same_origin?(third.iri, note.iri)).to be_true }

        it "returns 400" do
          post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
          expect(JSON.parse(response.body)["msg"]).to eq("object not attributed to actor")
          expect(response.status_code).to eq(400)
        end
      end

      it "returns 502 if the fetch of the object fails transiently" do
        create.object_iri = "https://remote/objects/timeout-error"
        headers = Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", create.to_json_ld(false), "application/json")
        post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(false)
        expect(JSON.parse(response.body)["msg"]).to eq("object not present")
        expect(response.status_code).to eq(502)
      end

      it "returns 502 if the fetch of the attributed to actor fails transiently" do
        create.object = note
        note.attributed_to_iri = "https://remote/actors/timeout-error"
        post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
        expect(JSON.parse(response.body)["msg"]).to eq("object not attributed to actor")
        expect(response.status_code).to eq(502)
      end

      it "fetches object if remote" do
        create.object_iri = note.iri
        headers = Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", create.to_json_ld(false), "application/json")
        post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(false)
        expect(HTTP::Client.last?).to match("GET #{note.iri}")
      end

      it "doesn't fetch the object if embedded" do
        create.object = note
        post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
        expect(HTTP::Client.last?).to be_nil
      end

      it "saves the object" do
        create.object = note
        expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
          .to change { ActivityPub::Object.count(iri: note.iri) }.by(1)
      end

      it "puts the activity in the actor's inbox" do
        create.object = note
        expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
          .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
      end

      it "does not put the activity in the actor's notifications" do
        create.object = note
        expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
          .not_to change { Notification.count(from_iri: actor.iri) }
      end

      it "puts the object in the actor's timeline" do
        create.object = note
        expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
          .to change { Timeline.count(from_iri: actor.iri) }.by(1)
      end

      context "and the object's already in the timeline" do
        let_create!(:timeline_create, owner: actor, object: note)

        it "does not put the object in the actor's timeline" do
          create.object = note
          expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
            .not_to change { Timeline.count(from_iri: actor.iri) }
        end
      end

      context "and it is delivered to another account's inbox" do
        let!(other_account) { register.actor }

        let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{other_account.username}/inbox", create.to_json_ld(true), "application/json") }

        it "puts the activity in the addressed account's inbox" do
          create.object = note
          expect { post "/actors/#{other_account.username}/inbox", headers, create.to_json_ld(true) }
            .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
        end

        it "does not put the activity in the inbox it was delivered to" do
          create.object = note
          post "/actors/#{other_account.username}/inbox", headers, create.to_json_ld(true)
          expect(Relationship::Content::Inbox.count(from_iri: other_account.iri)).to eq(0)
        end

        it "is successful" do
          create.object = note
          post "/actors/#{other_account.username}/inbox", headers, create.to_json_ld(true)
          expect(response.status_code).to eq(200)
        end
      end

      context "and the object's a reply to some object" do
        let_build(:object, named: parent)

        before_each do
          note.assign(in_reply_to: parent).save
        end

        it "does not put the object in the actor's timeline" do
          create.object = note
          expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
            .not_to change { Timeline.count(from_iri: actor.iri) }
        end
      end

      context "and the object's a reply to the actor's object" do
        let_create(:object, named: parent, attributed_to: actor)

        before_each do
          note.assign(in_reply_to: parent).save
        end

        it "puts the object in the actor's notifications" do
          create.object = note
          expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
            .to change { Notification.count(from_iri: actor.iri) }.by(1)
        end
      end

      context "and object mentions the actor" do
        let_build(:mention, name: "local recipient", href: actor.iri)
        let_build(:note, attributed_to: other, mentions: [mention])

        it "puts the activity in the actor's notifications" do
          create.object = note
          expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
            .to change { Notification.count(from_iri: actor.iri) }.by(1)
        end
      end

      context "and the activity is addressed to the other's followers" do
        before_each do
          other.assign(followers: "#{other.iri}/followers").save
          create.assign(to: ["#{other.iri}/followers"])
        end

        it "does not put the activity in the actor's inbox" do
          create.object = note
          expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
            .not_to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }
        end

        it "is successful" do
          create.object = note
          post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
          expect(response.status_code).to eq(200)
        end

        context "and the actor follows other" do
          before_each do
            actor.follow(other, confirmed: true).save
          end

          it "puts the activity in the actor's inbox" do
            create.object = note
            expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
              .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
          end
        end
      end

      context "and the activity is addressed to the public collection" do
        before_each do
          create.assign(to: [PUBLIC])
        end

        it "does not put the activity in the actor's inbox" do
          create.object = note
          expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
            .not_to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }
        end

        it "is successful" do
          create.object = note
          post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
          expect(response.status_code).to eq(200)
        end

        context "and the actor follows other" do
          before_each do
            actor.follow(other, confirmed: true).save
          end

          it "puts the activity in the actor's inbox" do
            create.object = note
            expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
              .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
          end
        end
      end

      context "signature is not valid but the remote object can be fetched" do
        let(headers) { Ktistec::Signature.sign(other, "", "{}", "") }

        before_each { create.object = note }

        it "checks for the existence of the object" do
          post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
          expect(HTTP::Client.requests).to have("GET #{note.iri}")
        end

        it "saves the object" do
          expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
            .to change { note.class.find?(note.iri) }.from(nil)
        end

        it "succeeds" do
          post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
          expect(response.status_code).to eq(200)
        end

        context "but the fetch of the object fails transiently" do
          let_build(:note, attributed_to: other, iri: "https://remote/objects/timeout-error")

          it "returns 502" do
            post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
            expect(response.status_code).to eq(502)
          end
        end
      end

      it "is successful" do
        create.object = note
        post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
        expect(response.status_code).to eq(200)
      end
    end

    context "on update (object)" do
      let_build(:note, attributed_to: other)
      let_build(:update, actor: other, object: nil, to: [actor.iri])

      let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", update.to_json_ld(true), "application/json") }

      # it's an update so the note already exists
      before_each { HTTP::Client.objects << note.save.assign(content: "content") }

      it "returns 400 if no object is included" do
        post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true)
        expect(response.status_code).to eq(400)
      end

      context "and the object is attributed to another actor on other's origin" do
        let_create(:actor, named: :third)

        before_each { update.object = note.assign(attributed_to: third) }

        pre_condition { expect(Ktistec::Util.same_origin?(third.iri, note.iri)).to be_true }

        it "returns 400" do
          post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true)
          expect(JSON.parse(response.body)["msg"]).to eq("object not attributed to actor")
          expect(response.status_code).to eq(400)
        end
      end

      it "returns 502 if the fetch of the object fails transiently" do
        update.object_iri = "https://remote/objects/timeout-error"
        headers = Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", update.to_json_ld(false), "application/json")
        post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(false)
        expect(JSON.parse(response.body)["msg"]).to eq("object not present")
        expect(response.status_code).to eq(502)
      end

      it "returns 502 if the fetch of the attributed to actor fails transiently" do
        update.object = note
        note.attributed_to_iri = "https://remote/actors/timeout-error"
        post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true)
        expect(JSON.parse(response.body)["msg"]).to eq("object not attributed to actor")
        expect(response.status_code).to eq(502)
      end

      it "fetches object if remote" do
        update.object_iri = note.iri
        headers = Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", update.to_json_ld(false), "application/json")
        post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(false)
        expect(HTTP::Client.last?).to match("GET #{note.iri}")
      end

      it "doesn't fetch the object if embedded" do
        update.object = note
        post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true)
        expect(HTTP::Client.last?).to be_nil
      end

      it "updates the object" do
        update.object = note
        expect { post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true) }
          .to change { ActivityPub::Object.find(note.iri).content }
      end

      it "puts the activity in the actor's inbox" do
        update.object = note
        expect { post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true) }
          .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
      end

      it "is successful" do
        update.object = note
        post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true)
        expect(response.status_code).to eq(200)
      end

      context "signature is not valid but the remote object can be fetched" do
        let(headers) { Ktistec::Signature.sign(other, "", "{}", "") }

        before_each { update.object = note }

        it "checks for the existence of the object" do
          post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true)
          expect(HTTP::Client.requests).to have("GET #{note.iri}")
        end

        it "updates the saved object" do
          expect { post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true) }
            .to change { note.reload!.content }.to("content")
        end

        it "succeeds" do
          post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true)
          expect(response.status_code).to eq(200)
        end

        context "but the fetch of the object fails transiently" do
          let_build(:note, attributed_to: other, iri: "https://remote/objects/timeout-error")

          it "returns 502" do
            post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true)
            expect(response.status_code).to eq(502)
          end
        end
      end

      context "and the object's a reply to the actor's object" do
        let_create(:object, named: parent, attributed_to: actor)

        before_each do
          note.assign(in_reply_to: parent).save
        end

        it "puts the object in the actor's notifications" do
          update.object = note
          expect { post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true) }
            .to change { Notification.count(from_iri: actor.iri) }.by(1)
        end
      end

      context "and object mentions the actor" do
        let_build(:mention, name: "local recipient", href: actor.iri)
        let_build(:note, attributed_to: other, mentions: [mention])

        it "puts the activity in the actor's notifications" do
          update.object = note
          expect { post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true) }
            .to change { Notification.count(from_iri: actor.iri) }.by(1)
        end
      end
    end

    context "on update (actor)" do
      let_build(:update, actor: other, object: nil, to: [actor.iri])

      let(json_ld) { update.to_json_ld(recursive: true) }

      let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", json_ld, "application/json") }

      before_each { other.assign(name: "Updated Name") }

      it "returns 400 if no actor is included" do
        post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true)
        expect(response.status_code).to eq(400)
      end

      let_create(:actor, named: :third)

      it "returns 400 if the actor is not the one being updated" do
        update.object = third
        post "/actors/#{actor.username}/inbox", headers, json_ld
        expect(response.status_code).to eq(400)
      end

      it "fetches actor if remote" do
        update.object_iri = other.iri
        headers = Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", update.to_json_ld(false), "application/json")
        post "/actors/#{actor.username}/inbox", headers, json_ld
        expect(HTTP::Client.last?).to match("GET #{other.iri}")
      end

      it "doesn't fetch the actor if embedded" do
        update.object = other
        post "/actors/#{actor.username}/inbox", headers, json_ld
        expect(HTTP::Client.last?).to be_nil
      end

      it "updates the actor" do
        update.object = other
        expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
          .to change { ActivityPub::Actor.find(other.iri).name }.to("Updated Name")
      end

      it "puts the activity in the actor's inbox" do
        update.object = other
        expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
          .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
      end

      it "is successful" do
        update.object = other
        post "/actors/#{actor.username}/inbox", headers, json_ld
        expect(response.status_code).to eq(200)
      end

      context "and the embedded actor claims a handle" do
        let(claimed) { "#{other.username}@remote" }

        let(json_ld) do
          doc = JSON.parse(update.to_json_ld(recursive: true)).as_h
          doc["object"] = actor_claiming_handle(other, claimed)
          doc.to_json
        end

        it "stores the verified handle" do
          update.object = other
          expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
            .to change { ActivityPub::Actor.find?(other.iri).try(&.verified_handle) }
              .from(nil).to(claimed)
        end

        context "that does not verify" do
          let(claimed) { "#{other.username}@elsewhere" }

          it "does not store the handle" do
            update.object = other
            post "/actors/#{actor.username}/inbox", headers, json_ld
            expect(ActivityPub::Actor.find(other.iri).verified_handle).to be_nil
          end
        end
      end
    end

    context "on a spoofed update of a cached object" do
      let_create(:actor, named: third, iri: "https://elsewhere.test/actors/#{random_string}")
      let_create!(:object, named: theirs, iri: "https://elsewhere.test/objects/#{random_string}", attributed_to: third, content: "original")

      let(activity_iri) { "https://elsewhere.test/activities/#{random_string}" }

      let(json_ld) do
        {
          "@context" => "https://www.w3.org/ns/activitystreams",
          "@id"      => activity_iri,
          "@type"    => "Update",
          "actor"    => other.iri,
          "to"       => [actor.iri],
          "object"   => {
            "@id"          => theirs.iri,
            "@type"        => "Note",
            "content"      => "spoofed",
            "attributedTo" => other.iri,
          },
        }.to_json
      end

      let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", json_ld, "application/json") }

      it "returns 400" do
        post "/actors/#{actor.username}/inbox", headers, json_ld
        expect(response.status_code).to eq(400)
      end

      it "does not change the object" do
        expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
          .not_to change { ActivityPub::Object.find(theirs.iri).content }
      end
    end

    context "on follow" do
      let_build(:follow, actor: nil, object: nil, to: [actor.iri])

      let(headers) { HTTP::Headers{"Content-Type" => "application/json"} }

      it "returns 400 if actor is missing" do
        follow.object = actor
        HTTP::Client.activities << follow
        post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true)
        expect(response.status_code).to eq(400)
      end

      it "returns 400 if object is missing" do
        follow.actor = other
        HTTP::Client.activities << follow
        post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true)
        expect(response.status_code).to eq(400)
      end

      it "returns 502 if the fetch of the object fails transiently" do
        follow.actor = other
        follow.object_iri = "https://remote/actors/timeout-error"
        HTTP::Client.activities << follow
        post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true)
        expect(JSON.parse(response.body)["msg"]).to eq("object not present")
        expect(response.status_code).to eq(502)
      end

      context "when object is this account" do
        before_each do
          follow.actor = other
          follow.object = actor
        end

        let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", follow.to_json_ld(true), "application/json") }

        it "creates an unconfirmed follow relationship" do
          expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
            .to change { Relationship::Social::Follow.count(to_iri: actor.iri, confirmed: false) }.by(1)
        end

        it "puts the activity in the actor's inbox" do
          expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
            .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
        end

        it "puts the activity in the actor's notifications" do
          expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
            .to change { Notification.count(from_iri: actor.iri) }.by(1)
        end

        it "does not put the object in the actor's timeline" do
          expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
            .not_to change { Timeline.count(from_iri: actor.iri) }
        end

        context "and activity isn't addressed" do
          before_each do
            follow.to.try(&.clear)
          end

          it "puts the activity in the actor's inbox" do
            expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
              .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
          end

          it "succeeds" do
            post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true)
            expect(response.status_code).to eq(200)
          end
        end
      end

      context "when object is not this account" do
        before_each do
          follow.actor = other
          follow.object = other
        end

        let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", follow.to_json_ld(true), "application/json") }

        it "does not create a follow relationship" do
          expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
            .not_to change { Relationship::Social::Follow.count }
        end

        it "puts the activity in the actor's inbox" do
          expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
            .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
        end

        it "does not put the activity in the actor's notifications" do
          expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
            .not_to change { Notification.count(from_iri: actor.iri) }
        end

        it "does not put the object in the actor's timeline" do
          expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
            .not_to change { Timeline.count(from_iri: actor.iri) }
        end

        context "and activity isn't addressed" do
          before_each do
            follow.to.try(&.clear)
          end

          it "does not put the activity in the actor's inbox" do
            expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
              .not_to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }
          end

          it "succeeds" do
            post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true)
            expect(response.status_code).to eq(200)
          end
        end
      end

      context "when object is another local account" do
        let(followed) { register.actor }

        before_each do
          follow.actor = other
          follow.object = followed
        end

        let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", follow.to_json_ld(true), "application/json") }

        it "creates an unconfirmed follow relationship for the followed account" do
          expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
            .to change { Relationship::Social::Follow.count(to_iri: followed.iri, confirmed: false) }.by(1)
        end

        it "puts the activity in the followed account's inbox" do
          expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
            .to change { Relationship::Content::Inbox.count(from_iri: followed.iri) }.by(1)
        end

        it "puts the activity in the followed account's notifications" do
          expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
            .to change { Notification.count(from_iri: followed.iri) }.by(1)
        end

        it "puts the activity in the receiving account's inbox" do
          expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
            .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
        end

        it "does not create a follow relationship for the receiving account" do
          expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
            .not_to change { Relationship::Social::Follow.count(to_iri: actor.iri) }
        end

        it "does not put the activity in the receiving account's notifications" do
          expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
            .not_to change { Notification.count(from_iri: actor.iri) }
        end

        context "and activity isn't addressed" do
          before_each do
            follow.to.try(&.clear)
          end

          it "puts the activity in the followed account's inbox" do
            expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
              .to change { Relationship::Content::Inbox.count(from_iri: followed.iri) }.by(1)
          end

          it "does not put the activity in the receiving account's inbox" do
            expect { post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true) }
              .not_to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }
          end

          it "succeeds" do
            post "/actors/#{actor.username}/inbox", headers, follow.to_json_ld(true)
            expect(response.status_code).to eq(200)
          end
        end
      end
    end

    context "on quote request" do
      let_create(:note, named: :quoted_post, attributed_to: actor, local: true)
      let_build(:note, named: :quoting_post, attributed_to: other)
      let_build(:quote_request, actor: other, object: nil, instrument: nil)

      let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", quote_request.to_json_ld(true), "application/json") }

      it "returns 400 if no object is included" do
        post "/actors/#{actor.username}/inbox", headers, quote_request.to_json_ld(true)
        expect(response.status_code).to eq(400)
      end

      it "returns 502 if the fetch of the object fails transiently" do
        quote_request.object_iri = "https://remote/objects/timeout-error"
        post "/actors/#{actor.username}/inbox", headers, quote_request.to_json_ld(true)
        expect(JSON.parse(response.body)["msg"]).to eq("object not present")
        expect(response.status_code).to eq(502)
      end

      it "returns 400 if object is not local" do
        quote_request.assign(object: quoting_post) # intentionally use non-local `quoting_post`
        post "/actors/#{actor.username}/inbox", headers, quote_request.to_json_ld(true)
        expect(response.status_code).to eq(400)
      end

      context "and a local object" do
        before_each { quote_request.assign(object: quoted_post) }

        it "returns 400 if object is not visible" do
          quoted_post.assign(visible: false).save
          post "/actors/#{actor.username}/inbox", headers, quote_request.to_json_ld(true)
          expect(response.status_code).to eq(400)
        end

        it "accepts the quote request" do
          post "/actors/#{actor.username}/inbox", headers, quote_request.to_json_ld(true)
          expect(response.status_code).to eq(200)
        end

        context "and the request has already been received" do
          before_each { post "/actors/#{actor.username}/inbox", headers, quote_request.to_json_ld(true) }

          it "does not answer it a second time" do
            expect { post "/actors/#{actor.username}/inbox", headers, quote_request.to_json_ld(true) }
              .not_to change { ActivityPub::Activity::Reject.count }
          end

          it "succeeds" do
            post "/actors/#{actor.username}/inbox", headers, quote_request.to_json_ld(true)
            expect(response.status_code).to eq(200)
          end
        end
      end

      it "accepts the quote request" do
        quote_request.assign(object: quoted_post, instrument: quoting_post)
        post "/actors/#{actor.username}/inbox", headers, quote_request.to_json_ld(true)
        expect(response.status_code).to eq(200)
      end
    end

    context "on accept (follow)" do
      let_create!(:follow_relationship, named: :relationship, actor: actor, object: other, confirmed: false)
      let_create(:follow, actor: actor, object: other)
      let_build(:accept, actor: other, object: follow)

      let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", accept.to_json_ld, "application/json") }

      it "returns 400 if relationship does not exist" do
        relationship.destroy
        post "/actors/#{actor.username}/inbox", headers, accept.to_json_ld
        expect(response.status_code).to eq(400)
      end

      it "returns 400 if related activity does not exist" do
        follow.destroy
        post "/actors/#{actor.username}/inbox", headers, accept.to_json_ld(recursive: false)
        expect(response.status_code).to eq(400)
      end

      it "returns 400 if it's not accepting the actor's follow" do
        follow.assign(actor: other).save
        post "/actors/#{actor.username}/inbox", headers, accept.to_json_ld
        expect(response.status_code).to eq(400)
      end

      it "accepts the relationship" do
        expect { post "/actors/#{actor.username}/inbox", headers, accept.to_json_ld }
          .to change { relationship.reload!.confirmed }
        expect(response.status_code).to eq(200)
      end

      it "accepts the relationship even if previously received" do
        accept.save
        expect { post "/actors/#{actor.username}/inbox", headers, accept.to_json_ld }
          .to change { relationship.reload!.confirmed }
        expect(response.status_code).to eq(200)
      end

      context "and it is delivered to another account's inbox" do
        let(other_account) { register.actor }

        let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{other_account.username}/inbox", accept.to_json_ld, "application/json") }

        it "accepts the relationship" do
          expect { post "/actors/#{other_account.username}/inbox", headers, accept.to_json_ld }
            .to change { relationship.reload!.confirmed }
        end

        it "puts the activity in the following account's inbox" do
          expect { post "/actors/#{other_account.username}/inbox", headers, accept.to_json_ld }
            .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
        end

        it "does not put the activity in the receiving account's inbox" do
          expect { post "/actors/#{other_account.username}/inbox", headers, accept.to_json_ld }
            .not_to change { Relationship::Content::Inbox.count(from_iri: other_account.iri) }
        end

        it "succeeds" do
          post "/actors/#{other_account.username}/inbox", headers, accept.to_json_ld
          expect(response.status_code).to eq(200)
        end
      end
    end

    context "on accept (quote request)" do
      let_create(:object, named: :quoted_post, attributed_to: other)
      let_create(:quote_request, actor: actor, object: quoted_post)
      let_build(:accept, actor: other, object: quote_request)

      let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", accept.to_json_ld, "application/json") }

      it "returns 400 if related activity does not exist" do
        quote_request.destroy
        post "/actors/#{actor.username}/inbox", headers, accept.to_json_ld(recursive: false)
        expect(response.status_code).to eq(400)
      end

      it "returns 400 if it's not accepting the actor's quote request" do
        quote_request.assign(actor: other).save
        post "/actors/#{actor.username}/inbox", headers, accept.to_json_ld
        expect(response.status_code).to eq(400)
      end

      it "returns 400 if the quoted post does not exist" do
        quoted_post.destroy
        post "/actors/#{actor.username}/inbox", headers, accept.to_json_ld
        expect(response.status_code).to eq(400)
      end

      it "accepts the quote request" do
        post "/actors/#{actor.username}/inbox", headers, accept.to_json_ld
        expect(response.status_code).to eq(200)
      end

      it "accepts the quote request even if previously received" do
        accept.save
        post "/actors/#{actor.username}/inbox", headers, accept.to_json_ld
        expect(response.status_code).to eq(200)
      end

      context "and the accept is from an actor other than the quoted post's author" do
        let_create(:actor, named: :attacker, with_keys: true)
        let_build(:accept, named: :forged_accept, actor: attacker, object: quote_request)

        let(headers) { Ktistec::Signature.sign(attacker, "https://test.test/actors/#{actor.username}/inbox", forged_accept.to_json_ld, "application/json") }

        pre_condition { expect(quoted_post.attributed_to).not_to eq(attacker) }

        it "returns 400" do
          post "/actors/#{actor.username}/inbox", headers, forged_accept.to_json_ld
          expect(response.status_code).to eq(400)
        end
      end
    end

    context "on reject (follow)" do
      let_create!(:follow_relationship, named: :relationship, actor: actor, object: other, confirmed: false)
      let_create(:follow, actor: actor, object: other)
      let_build(:reject, actor: other, object: follow)

      let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", reject.to_json_ld, "application/json") }

      it "returns 400 if relationship does not exist" do
        relationship.destroy
        post "/actors/#{actor.username}/inbox", headers, reject.to_json_ld
        expect(response.status_code).to eq(400)
      end

      it "returns 400 if related activity does not exist" do
        follow.destroy
        post "/actors/#{actor.username}/inbox", headers, reject.to_json_ld(recursive: false)
        expect(response.status_code).to eq(400)
      end

      it "returns 400 if it's not rejecting the actor's follow" do
        follow.assign(actor: other).save
        post "/actors/#{actor.username}/inbox", headers, reject.to_json_ld
        expect(response.status_code).to eq(400)
      end

      it "rejects the relationship" do
        expect { post "/actors/#{actor.username}/inbox", headers, reject.to_json_ld }
          .to change { relationship.reload!.confirmed }
        expect(response.status_code).to eq(200)
      end

      it "rejects the relationship even if previously received" do
        reject.save
        expect { post "/actors/#{actor.username}/inbox", headers, reject.to_json_ld }
          .to change { relationship.reload!.confirmed }
        expect(response.status_code).to eq(200)
      end

      context "and it is delivered to another account's inbox" do
        let(other_account) { register.actor }

        let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{other_account.username}/inbox", reject.to_json_ld, "application/json") }

        it "accepts the relationship" do
          expect { post "/actors/#{other_account.username}/inbox", headers, reject.to_json_ld }
            .to change { relationship.reload!.confirmed }
        end

        it "puts the activity in the following account's inbox" do
          expect { post "/actors/#{other_account.username}/inbox", headers, reject.to_json_ld }
            .to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }.by(1)
        end

        it "does not put the activity in the receiving account's inbox" do
          expect { post "/actors/#{other_account.username}/inbox", headers, reject.to_json_ld }
            .not_to change { Relationship::Content::Inbox.count(from_iri: other_account.iri) }
        end

        it "succeeds" do
          post "/actors/#{other_account.username}/inbox", headers, reject.to_json_ld
          expect(response.status_code).to eq(200)
        end
      end
    end

    context "on reject (quote request)" do
      let_create(:object, named: :quoted_post, attributed_to: other)
      let_create(:quote_request, actor: actor, object: quoted_post)
      let_build(:reject, actor: other, object: quote_request)

      let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", reject.to_json_ld, "application/json") }

      it "returns 400 if related activity does not exist" do
        quote_request.destroy
        post "/actors/#{actor.username}/inbox", headers, reject.to_json_ld(recursive: false)
        expect(response.status_code).to eq(400)
      end

      it "returns 400 if it's not rejecting the actor's quote request" do
        quote_request.assign(actor: other).save
        post "/actors/#{actor.username}/inbox", headers, reject.to_json_ld
        expect(response.status_code).to eq(400)
      end

      it "returns 400 if the quoted post does not exist" do
        quoted_post.destroy
        post "/actors/#{actor.username}/inbox", headers, reject.to_json_ld
        expect(response.status_code).to eq(400)
      end

      it "rejects the quote request" do
        post "/actors/#{actor.username}/inbox", headers, reject.to_json_ld
        expect(response.status_code).to eq(200)
      end

      it "rejects the quote request even if previously received" do
        reject.save
        post "/actors/#{actor.username}/inbox", headers, reject.to_json_ld
        expect(response.status_code).to eq(200)
      end

      context "and the reject is from an actor other than the quoted post's author" do
        let_create(:actor, named: :attacker, with_keys: true)
        let_build(:reject, named: :forged_reject, actor: attacker, object: quote_request)

        let(headers) { Ktistec::Signature.sign(attacker, "https://test.test/actors/#{actor.username}/inbox", forged_reject.to_json_ld, "application/json") }

        pre_condition { expect(quoted_post.attributed_to).not_to eq(attacker) }

        it "returns 400" do
          post "/actors/#{actor.username}/inbox", headers, forged_reject.to_json_ld
          expect(response.status_code).to eq(400)
        end
      end
    end

    context "when undoing" do
      let_create!(:follow_relationship, named: :relationship, actor: other, object: actor)
      let_build(:undo, actor: other, object: nil)

      let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", undo.to_json_ld, "application/json") }

      it "returns 400 when the undo names no object" do
        post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
        expect(response.status_code).to eq(400)
      end

      context "an announce" do
        let_create(:announce, actor: other)

        before_each do
          undo.assign(object: announce)
        end

        it "returns 400 if related activity does not exist" do
          announce.destroy
          post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld(recursive: false)
          expect(response.status_code).to eq(400)
        end

        it "returns 400 if the announce and undo aren't from the same actor" do
          announce.assign(actor: actor).save
          post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
          expect(response.status_code).to eq(400)
        end

        it "does not put the activity in the actor's inbox" do
          expect { post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld }
            .not_to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }
        end

        it "marks the announce as undone" do
          expect { post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld }
            .to change { announce.reload!.undone_at }
        end

        it "succeeds" do
          post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
          expect(response.status_code).to eq(200)
        end

        context "and the undo has already been delivered" do
          before_each do
            post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
          end

          pre_condition { expect(announce.reload!.undone_at).not_to be_nil }

          it "succeeds" do
            post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
            expect(response.status_code).to eq(200)
          end

          it "does not move the undo timestamp" do
            expect { post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld }
              .not_to change { announce.reload!.undone_at }
          end
        end

        context "but the embedded announce is incomplete" do
          let_build(:announce, named: :incomplete, iri: announce.iri, actor: nil, object: nil)

          before_each { undo.assign(object: incomplete) }

          it "succeeds" do
            post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
            expect(response.status_code).to eq(200)
          end

          it "marks the announce as undone" do
            expect { post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld }
              .to change { announce.reload!.undone_at }
          end

          context "but there is no record of the announce" do
            before_each { announce.destroy }

            it "returns 400" do
              post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
              expect(response.status_code).to eq(400)
            end
          end
        end
      end

      context "a like" do
        let_create(:like, actor: other)

        before_each do
          undo.assign(object: like)
        end

        it "returns 400 if related activity does not exist" do
          like.destroy
          post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld(recursive: false)
          expect(response.status_code).to eq(400)
        end

        it "returns 400 if the like and undo aren't from the same actor" do
          like.assign(actor: actor).save
          post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
          expect(response.status_code).to eq(400)
        end

        it "does not put the activity in the actor's inbox" do
          expect { post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld }
            .not_to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }
        end

        it "marks the like as undone" do
          expect { post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld }
            .to change { like.reload!.undone_at }
        end

        it "succeeds" do
          post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
          expect(response.status_code).to eq(200)
        end

        context "and the undo has already been delivered" do
          before_each do
            post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
          end

          pre_condition { expect(like.reload!.undone_at).not_to be_nil }

          it "succeeds" do
            post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
            expect(response.status_code).to eq(200)
          end

          it "does not move the undo timestamp" do
            expect { post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld }
              .not_to change { like.reload!.undone_at }
          end
        end
      end

      context "a dislike" do
        let_create(:dislike, actor: other)

        before_each do
          undo.assign(object: dislike)
        end

        it "returns 400 if related activity does not exist" do
          dislike.destroy
          post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld(recursive: false)
          expect(response.status_code).to eq(400)
        end

        it "returns 400 if the dislike and undo aren't from the same actor" do
          dislike.assign(actor: actor).save
          post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
          expect(response.status_code).to eq(400)
        end

        it "does not put the activity in the actor's inbox" do
          expect { post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld }
            .not_to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }
        end

        it "marks the dislike as undone" do
          expect { post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld }
            .to change { dislike.reload!.undone_at }
        end

        it "succeeds" do
          post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
          expect(response.status_code).to eq(200)
        end

        context "and the undo has already been delivered" do
          before_each do
            post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
          end

          pre_condition { expect(dislike.reload!.undone_at).not_to be_nil }

          it "succeeds" do
            post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
            expect(response.status_code).to eq(200)
          end

          it "does not move the undo timestamp" do
            expect { post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld }
              .not_to change { dislike.reload!.undone_at }
          end
        end
      end

      context "a follow" do
        let_create(:follow, actor: other, object: actor)

        before_each do
          undo.assign(object: follow)
        end

        it "returns 400 if relationship does not exist" do
          relationship.destroy
          post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
          expect(response.status_code).to eq(400)
        end

        it "returns 400 if related activity does not exist" do
          follow.destroy
          post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld(recursive: false)
          expect(response.status_code).to eq(400)
        end

        it "returns 400 if the follow to undo isn't for a local actor" do
          follow.assign(object: other).save
          post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
          expect(response.status_code).to eq(400)
        end

        it "returns 400 if the follow and undo aren't from the same actor" do
          follow.assign(actor: actor).save
          post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
          expect(response.status_code).to eq(400)
        end

        context "and the follow is for a local actor" do
          let(other_account) { register.actor }
          let_create!(:follow_relationship, named: :other_relationship, actor: other, object: other_account)

          before_each { follow.assign(object: other_account).save }

          it "destroys the relationship" do
            expect { post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld }
              .to change { Relationship::Social::Follow.count(from_iri: other.iri, to_iri: other_account.iri) }.by(-1)
          end

          it "marks the follow as undone" do
            expect { post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld }
              .to change { follow.reload!.undone_at }
          end

          it "succeeds" do
            post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
            expect(response.status_code).to eq(200)
          end
        end

        it "does not put the activity in the actor's inbox" do
          expect { post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld }
            .not_to change { Relationship::Content::Inbox.count(from_iri: actor.iri) }
        end

        it "destroys the relationship" do
          expect { post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld }
            .to change { Relationship::Social::Follow.count(from_iri: other.iri, to_iri: actor.iri) }.by(-1)
        end

        it "marks the follow as undone" do
          expect { post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld }
            .to change { follow.reload!.undone_at }
        end

        it "succeeds" do
          post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
          expect(response.status_code).to eq(200)
        end

        context "and the undo has already been delivered" do
          let(body) { undo.to_json_ld }
          let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", body, "application/json") }

          before_each do
            post "/actors/#{actor.username}/inbox", headers, body
          end

          pre_condition { expect(follow.reload!.undone_at).not_to be_nil }

          it "succeeds" do
            post "/actors/#{actor.username}/inbox", headers, body
            expect(response.status_code).to eq(200)
          end

          it "does not move the undo timestamp" do
            expect { post "/actors/#{actor.username}/inbox", headers, body }
              .not_to change { follow.reload!.undone_at }
          end

          context "and the payload does not embed the follow" do
            let(body) { undo.to_json_ld(recursive: false) }

            it "succeeds" do
              post "/actors/#{actor.username}/inbox", headers, body
              expect(response.status_code).to eq(200)
            end
          end
        end

        context "and the follow is already undone" do
          before_each { follow.undo! }

          it "succeeds" do
            post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld
            expect(response.status_code).to eq(200)
          end

          it "does not destroy the relationship" do
            expect { post "/actors/#{actor.username}/inbox", headers, undo.to_json_ld }
              .not_to change { Relationship::Social::Follow.count(from_iri: other.iri, to_iri: actor.iri) }
          end
        end
      end
    end

    context "when deleting" do
      context "an object" do
        let_create(:note, attributed_to: other)
        let_build(:delete, actor: other, object: note)

        let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", delete.to_json_ld, "application/json") }

        context "and the object is not in the database" do
          before_each { note.destroy }

          it "accepts the delete without verifying" do
            post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld
            expect(response.status_code).to eq(200)
          end

          it "makes no outbound requests" do
            post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld
            expect(response.status_code).to eq(200)
            expect(HTTP::Client.requests).to be_empty
          end

          it "does not save the delete" do
            expect { post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld }
              .not_to change { ActivityPub::Activity::Delete.count }
          end
        end

        it "returns 400 if the object isn't from the activity's actor" do
          note.assign(attributed_to: actor).save
          post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld
          expect(response.status_code).to eq(400)
        end

        it "marks the object as deleted" do
          expect { post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld }
            .to change { note.reload!.deleted_at }
        end

        context "and the object is special" do
          before_each { note.assign(special: "foobar").save }

          it "marks the object as deleted" do
            expect { post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld }
              .to change { ActivityPub::Object.find(note.iri, include_deleted: true, include_special: true).deleted_at }
          end
        end

        it "does not put the activity in the actor's inbox" do
          post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld
          expect(Relationship::Content::Inbox.count(from_iri: actor.iri)).to eq(0)
        end

        it "succeeds" do
          post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld
          expect(response.status_code).to eq(200)
        end

        context "and the delete has already been delivered" do
          before_each do
            post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld
          end

          pre_condition { expect(note.reload!.deleted_at).not_to be_nil }

          it "accepts the delete" do
            post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld
            expect(response.status_code).to eq(200)
          end

          it "does not move the deletion timestamp" do
            expect { post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld }
              .not_to change { note.reload!.deleted_at }
          end
        end

        context "and the object was a reply to the actor's object" do
          let_create(:object, named: parent, attributed_to: actor)
          let_create!(:notification_reply, owner: actor, object: note)

          before_each do
            note.assign(in_reply_to: parent).save
          end

          it "removes the reply notification" do
            expect { post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld }
              .to change { Notification.count(from_iri: actor.iri) }.by(-1)
          end
        end

        context "and the object mentioned the actor" do
          let_build(:mention, name: "local recipient", href: actor.iri)
          let_build(:note, attributed_to: other, mentions: [mention])
          let_create!(:notification_mention, owner: actor, object: note)

          it "removes the mention notification" do
            expect { post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld }
              .to change { Notification.count(from_iri: actor.iri) }.by(-1)
          end
        end

        context "using a tombstone" do
          let_build(:tombstone, iri: note.iri)

          let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", delete.to_json_ld(recursive: true), "application/json") }

          before_each { delete.object = tombstone }

          it "marks the object as deleted" do
            expect { post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld(recursive: true) }
              .to change { note.reload!.deleted_at }
          end

          it "succeeds" do
            post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld(recursive: true)
            expect(response.status_code).to eq(200)
          end
        end

        context "signature is not valid but the remote object no longer exists" do
          let(headers) { Ktistec::Signature.sign(other, "", "{}", "") }

          it "checks for the existence of the object" do
            post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld(recursive: true)
            expect(HTTP::Client.requests).to have("GET #{note.iri}")
          end

          it "marks the object as deleted" do
            expect { post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld(recursive: true) }
              .to change { note.reload!.deleted_at }
          end

          it "succeeds" do
            post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld(recursive: true)
            expect(response.status_code).to eq(200)
          end

          context "and the check fails transiently" do
            let_create(:note, iri: "https://remote/objects/timeout-error")

            it "returns 502" do
              post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld(recursive: true)
              expect(response.status_code).to eq(502)
            end
          end
        end
      end

      context "an actor" do
        let_build(:delete, actor: other, object: other)

        let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", delete.to_json_ld, "application/json") }

        context "and the actor is not in the database" do
          before_each { other.destroy }

          it "accepts the delete without verifying" do
            post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld
            expect(response.status_code).to eq(200)
          end

          it "makes no outbound requests" do
            post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld
            expect(response.status_code).to eq(200)
            expect(HTTP::Client.requests).to be_empty
          end

          it "does not save the delete" do
            expect { post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld }
              .not_to change { ActivityPub::Activity::Delete.count }
          end
        end

        it "returns 400 if the actor isn't the activity's actor" do
          delete.object = actor
          post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld
          expect(response.status_code).to eq(400)
        end

        it "marks the actor as deleted" do
          expect { post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld }
            .to change { other.reload!.deleted_at }
        end

        it "does not put the activity in the actor's inbox" do
          post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld
          expect(Relationship::Content::Inbox.count(from_iri: actor.iri)).to eq(0)
        end

        it "succeeds" do
          post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld
          expect(response.status_code).to eq(200)
        end

        context "and the delete has already been delivered" do
          before_each do
            post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld
          end

          pre_condition { expect(other.reload!.deleted_at).not_to be_nil }

          it "accepts the delete" do
            post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld
            expect(response.status_code).to eq(200)
          end

          it "does not move the deletion timestamp" do
            expect { post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld }
              .not_to change { other.reload!.deleted_at }
          end
        end

        context "signature is not valid but the remote actor no longer exists" do
          let(headers) { Ktistec::Signature.sign(other, "", "{}", "") }

          it "checks for the existence of the actor" do
            post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld
            expect(HTTP::Client.requests).to have("GET #{other.iri}")
          end

          it "marks the actor as deleted" do
            expect { post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld }
              .to change { other.reload!.deleted_at }
          end

          it "succeeds" do
            post "/actors/#{actor.username}/inbox", headers, delete.to_json_ld
            expect(response.status_code).to eq(200)
          end
        end
      end
    end

    context "Lemmy compatibility" do
      let_create(:group, named: :community, iri: "https://lemmy.ml/c/opensource", with_keys: true)
      let_create(:actor, named: :lemmy_user, iri: "https://lemmy.world/u/testuser")

      let(headers) { HTTP::Headers{"Content-Type" => "application/json"} }

      context "wrapped Create activity (post)" do
        let_build(:object, named: :page, attributed_to: lemmy_user)
        let_build(:create, actor: lemmy_user, object: page)
        let_build(:announce, actor: community, object_iri: create.iri)

        let(wrapped_json) do
          # manually construct Announce{Create{Page}} like Lemmy sends
          {
            "@context" => "https://www.w3.org/ns/activitystreams",
            "type"     => "Announce",
            "id"       => announce.iri,
            "actor"    => community.iri,
            "object"   => JSON.parse(create.to_json_ld(recursive: true)),
          }.to_json
        end

        before_each do
          # the inner Create activity needs to be fetchable for verification
          HTTP::Client.activities << create
          HTTP::Client.objects << page
        end

        it "saves the inner Create activity" do
          expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
            .to change { ActivityPub::Activity::Create.count }.by(1)
        end

        it "saves the Object" do
          expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
            .to change { ActivityPub::Object.count }.by(1)
        end

        it "does not save the Announce wrapper" do
          expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
            .not_to change { ActivityPub::Activity::Announce.count }
        end

        it "is successful" do
          post "/actors/#{actor.username}/inbox", headers, wrapped_json
          expect(response.status_code).to eq(200)
        end
      end

      context "wrapped Create activity (comment)" do
        let_build(:note, attributed_to: lemmy_user)
        let_build(:create, actor: lemmy_user, object: note)
        let_build(:announce, actor: community, object_iri: create.iri)

        let(wrapped_json) do
          {
            "@context" => "https://www.w3.org/ns/activitystreams",
            "type"     => "Announce",
            "id"       => announce.iri,
            "actor"    => community.iri,
            "object"   => JSON.parse(create.to_json_ld(recursive: true)),
          }.to_json
        end

        before_each do
          HTTP::Client.activities << create
          HTTP::Client.objects << note
        end

        it "saves the inner Create activity" do
          expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
            .to change { ActivityPub::Activity::Create.count }.by(1)
        end

        it "saves the Note" do
          expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
            .to change { ActivityPub::Object.count }.by(1)
        end

        it "is successful" do
          post "/actors/#{actor.username}/inbox", headers, wrapped_json
          expect(response.status_code).to eq(200)
        end
      end

      context "wrapped Like activity" do
        let_create(:object, attributed_to: actor)
        let_build(:like, actor: lemmy_user, object: object)
        let_build(:announce, actor: community, object_iri: like.iri)

        let(wrapped_json) do
          {
            "@context" => "https://www.w3.org/ns/activitystreams",
            "type"     => "Announce",
            "id"       => announce.iri,
            "actor"    => community.iri,
            "object"   => JSON.parse(like.to_json_ld),
          }.to_json
        end

        let(headers) { Ktistec::Signature.sign(community, "https://test.test/actors/#{actor.username}/inbox", wrapped_json, "application/json") }

        context "served at its origin" do
          before_each { HTTP::Client.activities << like }

          it "saves the inner Like activity" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .to change { ActivityPub::Activity::Like.count }.by(1)
          end

          it "does not save the Announce wrapper" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .not_to change { ActivityPub::Activity::Announce.count }
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, wrapped_json
            expect(response.status_code).to eq(200)
          end
        end

        context "not served at its origin" do
          it "does not save the inner Like activity" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .not_to change { ActivityPub::Activity::Like.count }
          end

          it "does not save the Announce wrapper" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .not_to change { ActivityPub::Activity::Announce.count }
          end

          it "returns 400" do
            post "/actors/#{actor.username}/inbox", headers, wrapped_json
            expect(response.status_code).to eq(400)
          end

          context "and the object names the community in its audience" do
            let_create(:object, attributed_to: actor, audience: [community.iri])

            it "returns 400" do
              post "/actors/#{actor.username}/inbox", headers, wrapped_json
              expect(response.status_code).to eq(400)
            end

            context "and a local account follows the community" do
              let_create!(:follow_relationship, actor: actor, object: community)

              pre_condition { expect(Ktistec::Util.same_origin?(lemmy_user.iri, community.iri)).to be_false }

              it "does not save the inner Like activity" do
                expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                  .not_to change { ActivityPub::Activity::Like.count }
              end

              it "is successful" do
                post "/actors/#{actor.username}/inbox", headers, wrapped_json
                expect(response.status_code).to eq(200)
              end

              context "but the fetch of the Like fails transiently" do
                let_build(:like, actor: lemmy_user, object: object, iri: "https://lemmy.world/activities/like/timeout-error")

                it "returns 502" do
                  post "/actors/#{actor.username}/inbox", headers, wrapped_json
                  expect(JSON.parse(response.body)["msg"]).to eq("can't be verified")
                  expect(response.status_code).to eq(502)
                end
              end

              context "and the voter is on the community's origin" do
                let_create(:actor, named: :voter, iri: "https://lemmy.ml/u/voter")
                let_build(:like, actor: voter, object: object)

                it "saves the inner Like activity" do
                  expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                    .to change { ActivityPub::Activity::Like.count }.by(1)
                end
              end

              context "and the inner activity's actor is local" do
                let_build(:like, actor: actor, object: object)

                context "but we never sent it (a forgery)" do
                  it "does not save the inner Like activity" do
                    expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                      .not_to change { ActivityPub::Activity::Like.count }
                  end

                  it "warns of the forgery" do
                    entries = capture_log("inbox") { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                    expect(entries.select(&.severity.warn?).map(&.message)).to have(/relayed unknown local activity/)
                  end

                  it "is successful" do
                    post "/actors/#{actor.username}/inbox", headers, wrapped_json
                    expect(response.status_code).to eq(200)
                  end
                end

                context "and we sent it (an echo)" do
                  before_each { like.save }

                  it "logs the echo" do
                    entries = capture_log("inbox") { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                    expect(entries.select(&.severity.trace?).map(&.message)).to have(/relayed known local activity/)
                  end

                  context "and we since undid it" do
                    before_each { like.undo! }

                    it "logs the echo" do
                      entries = capture_log("inbox") { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                      expect(entries.select(&.severity.trace?).map(&.message)).to have(/relayed known local activity/)
                    end
                  end
                end
              end
            end
          end

          context "and a local account follows the community" do
            let_create!(:follow_relationship, actor: actor, object: community)

            it "returns 400" do
              post "/actors/#{actor.username}/inbox", headers, wrapped_json
              expect(response.status_code).to eq(400)
            end
          end
        end
      end

      context "wrapped Dislike activity" do
        let_create(:object, attributed_to: actor)
        let_build(:dislike, actor: lemmy_user, object: object)
        let_build(:announce, actor: community, object_iri: dislike.iri)

        let(wrapped_json) do
          {
            "@context" => "https://www.w3.org/ns/activitystreams",
            "type"     => "Announce",
            "id"       => announce.iri,
            "actor"    => community.iri,
            "object"   => JSON.parse(dislike.to_json_ld),
          }.to_json
        end

        let(headers) { Ktistec::Signature.sign(community, "https://test.test/actors/#{actor.username}/inbox", wrapped_json, "application/json") }

        context "served at its origin" do
          before_each { HTTP::Client.activities << dislike }

          it "saves the inner Dislike activity" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .to change { ActivityPub::Activity::Dislike.count }.by(1)
          end

          it "does not save the Announce wrapper" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .not_to change { ActivityPub::Activity::Announce.count }
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, wrapped_json
            expect(response.status_code).to eq(200)
          end
        end

        context "not served at its origin" do
          it "does not save the inner Dislike activity" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .not_to change { ActivityPub::Activity::Dislike.count }
          end

          it "does not save the Announce wrapper" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .not_to change { ActivityPub::Activity::Announce.count }
          end

          it "returns 400" do
            post "/actors/#{actor.username}/inbox", headers, wrapped_json
            expect(response.status_code).to eq(400)
          end

          context "and the object names the community in its audience" do
            let_create(:object, attributed_to: actor, audience: [community.iri])

            it "returns 400" do
              post "/actors/#{actor.username}/inbox", headers, wrapped_json
              expect(response.status_code).to eq(400)
            end

            context "and a local account follows the community" do
              let_create!(:follow_relationship, actor: actor, object: community)

              pre_condition { expect(Ktistec::Util.same_origin?(lemmy_user.iri, community.iri)).to be_false }

              it "does not save the inner Dislike activity" do
                expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                  .not_to change { ActivityPub::Activity::Dislike.count }
              end

              it "is successful" do
                post "/actors/#{actor.username}/inbox", headers, wrapped_json
                expect(response.status_code).to eq(200)
              end

              context "but the fetch of the Dislike fails transiently" do
                let_build(:dislike, actor: lemmy_user, object: object, iri: "https://lemmy.world/activities/dislike/timeout-error")

                it "returns 502" do
                  post "/actors/#{actor.username}/inbox", headers, wrapped_json
                  expect(JSON.parse(response.body)["msg"]).to eq("can't be verified")
                  expect(response.status_code).to eq(502)
                end
              end

              context "and the voter is on the community's origin" do
                let_create(:actor, named: :voter, iri: "https://lemmy.ml/u/voter")
                let_build(:dislike, actor: voter, object: object)

                it "saves the inner Dislike activity" do
                  expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                    .to change { ActivityPub::Activity::Dislike.count }.by(1)
                end
              end

              context "and the inner activity's actor is local" do
                let_build(:dislike, actor: actor, object: object)

                context "but we never sent it (a forgery)" do
                  it "does not save the inner Dislike activity" do
                    expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                      .not_to change { ActivityPub::Activity::Dislike.count }
                  end

                  it "warns of the forgery" do
                    entries = capture_log("inbox") { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                    expect(entries.select(&.severity.warn?).map(&.message)).to have(/relayed unknown local activity/)
                  end

                  it "is successful" do
                    post "/actors/#{actor.username}/inbox", headers, wrapped_json
                    expect(response.status_code).to eq(200)
                  end
                end

                context "and we sent it (an echo)" do
                  before_each { dislike.save }

                  it "logs the echo" do
                    entries = capture_log("inbox") { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                    expect(entries.select(&.severity.trace?).map(&.message)).to have(/relayed known local activity/)
                  end

                  context "and we since undid it" do
                    before_each { dislike.undo! }

                    it "logs the echo" do
                      entries = capture_log("inbox") { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                      expect(entries.select(&.severity.trace?).map(&.message)).to have(/relayed known local activity/)
                    end
                  end
                end
              end
            end
          end

          context "and a local account follows the community" do
            let_create!(:follow_relationship, actor: actor, object: community)

            it "returns 400" do
              post "/actors/#{actor.username}/inbox", headers, wrapped_json
              expect(response.status_code).to eq(400)
            end
          end
        end
      end

      context "wrapped Update activity" do
        let_create(:object, attributed_to: lemmy_user)
        let_build(:update, actor: lemmy_user, object: object)
        let_build(:announce, actor: community, object_iri: update.iri)

        let(wrapped_json) do
          {
            "@context" => "https://www.w3.org/ns/activitystreams",
            "type"     => "Announce",
            "id"       => announce.iri,
            "actor"    => community.iri,
            "object"   => JSON.parse(update.to_json_ld(recursive: true)),
          }.to_json
        end

        before_each do
          HTTP::Client.activities << update
          HTTP::Client.objects << object
        end

        it "saves the inner Update activity" do
          expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
            .to change { ActivityPub::Activity::Update.count }.by(1)
        end

        it "is successful" do
          post "/actors/#{actor.username}/inbox", headers, wrapped_json
          expect(response.status_code).to eq(200)
        end
      end

      context "wrapped Undo activity" do
        let_create(:object, attributed_to: actor)
        let_build(:announce, actor: community, object_iri: undo.iri)
        let_build(:undo, actor: lemmy_user, object: activity)

        let(wrapped_json) do
          {
            "@context" => "https://www.w3.org/ns/activitystreams",
            "type"     => "Announce",
            "id"       => announce.iri,
            "actor"    => community.iri,
            "object"   => JSON.parse(undo.to_json_ld),
          }.to_json
        end

        let(headers) { Ktistec::Signature.sign(community, "https://test.test/actors/#{actor.username}/inbox", wrapped_json, "application/json") }

        context "of a Like" do
          let_create(:like, named: :activity, actor: lemmy_user, object: object)

          context "served at its origin" do
            before_each { HTTP::Client.activities << undo }

            it "saves the inner Undo activity" do
              expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                .to change { ActivityPub::Activity::Undo.count }.by(1)
            end

            it "undoes the like" do
              expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                .to change { activity.reload!.undone_at }
            end

            it "is successful" do
              post "/actors/#{actor.username}/inbox", headers, wrapped_json
              expect(response.status_code).to eq(200)
            end
          end

          context "not served at its origin" do
            it "does not save the inner Undo activity" do
              expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                .not_to change { ActivityPub::Activity::Undo.count }
            end

            it "returns 400" do
              post "/actors/#{actor.username}/inbox", headers, wrapped_json
              expect(response.status_code).to eq(400)
            end

            context "and the liked object names the community in its audience" do
              let_create(:object, attributed_to: actor, audience: [community.iri])

              it "returns 400" do
                post "/actors/#{actor.username}/inbox", headers, wrapped_json
                expect(response.status_code).to eq(400)
              end

              context "and a local account follows the community" do
                let_create!(:follow_relationship, actor: actor, object: community)

                pre_condition { expect(Ktistec::Util.same_origin?(lemmy_user.iri, community.iri)).to be_false }

                it "does not undo the like" do
                  expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                    .not_to change { activity.reload!.undone_at }
                end

                it "is successful" do
                  post "/actors/#{actor.username}/inbox", headers, wrapped_json
                  expect(response.status_code).to eq(200)
                end

                context "but the fetch of the Undo fails transiently" do
                  let_build(:undo, actor: lemmy_user, object: activity, iri: "https://lemmy.world/activities/undo/timeout-error")

                  it "returns 502" do
                    post "/actors/#{actor.username}/inbox", headers, wrapped_json
                    expect(JSON.parse(response.body)["msg"]).to eq("can't be verified")
                    expect(response.status_code).to eq(502)
                  end
                end

                context "and the voter is on the community's origin" do
                  let_create(:actor, named: :voter, iri: "https://lemmy.ml/u/voter")
                  let_create(:like, named: :activity, actor: voter, object: object)
                  let_build(:undo, actor: voter, object: activity)

                  it "undoes the like" do
                    expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                      .to change { activity.reload!.undone_at }
                  end
                end
              end
            end

            context "and a local account follows the community" do
              let_create!(:follow_relationship, actor: actor, object: community)

              it "returns 400" do
                post "/actors/#{actor.username}/inbox", headers, wrapped_json
                expect(response.status_code).to eq(400)
              end
            end
          end
        end

        context "of a Dislike" do
          let_create(:dislike, named: :activity, actor: lemmy_user, object: object)

          context "served at its origin" do
            before_each { HTTP::Client.activities << undo }

            it "saves the inner Undo activity" do
              expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                .to change { ActivityPub::Activity::Undo.count }.by(1)
            end

            it "undoes the dislike" do
              expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                .to change { activity.reload!.undone_at }
            end

            it "is successful" do
              post "/actors/#{actor.username}/inbox", headers, wrapped_json
              expect(response.status_code).to eq(200)
            end
          end

          context "not served at its origin" do
            it "does not save the inner Undo activity" do
              expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                .not_to change { ActivityPub::Activity::Undo.count }
            end

            it "returns 400" do
              post "/actors/#{actor.username}/inbox", headers, wrapped_json
              expect(response.status_code).to eq(400)
            end

            context "and the disliked object names the community in its audience" do
              let_create(:object, attributed_to: actor, audience: [community.iri])

              it "returns 400" do
                post "/actors/#{actor.username}/inbox", headers, wrapped_json
                expect(response.status_code).to eq(400)
              end

              context "and a local account follows the community" do
                let_create!(:follow_relationship, actor: actor, object: community)

                pre_condition { expect(Ktistec::Util.same_origin?(lemmy_user.iri, community.iri)).to be_false }

                it "does not undo the dislike" do
                  expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                    .not_to change { activity.reload!.undone_at }
                end

                it "is successful" do
                  post "/actors/#{actor.username}/inbox", headers, wrapped_json
                  expect(response.status_code).to eq(200)
                end

                context "but the fetch of the Undo fails transiently" do
                  let_build(:undo, actor: lemmy_user, object: activity, iri: "https://lemmy.world/activities/undo/timeout-error")

                  it "returns 502" do
                    post "/actors/#{actor.username}/inbox", headers, wrapped_json
                    expect(JSON.parse(response.body)["msg"]).to eq("can't be verified")
                    expect(response.status_code).to eq(502)
                  end
                end

                context "and the voter is on the community's origin" do
                  let_create(:actor, named: :voter, iri: "https://lemmy.ml/u/voter")
                  let_create(:dislike, named: :activity, actor: voter, object: object)
                  let_build(:undo, actor: voter, object: activity)

                  it "undoes the dislike" do
                    expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                      .to change { activity.reload!.undone_at }
                  end
                end
              end
            end

            context "and a local account follows the community" do
              let_create!(:follow_relationship, actor: actor, object: community)

              it "returns 400" do
                post "/actors/#{actor.username}/inbox", headers, wrapped_json
                expect(response.status_code).to eq(400)
              end
            end
          end
        end
      end

      context "wrapped Delete activity (community relay)" do
        let_create(:actor, named: :moderator, iri: "https://other.example/u/mod")
        let_create(:object, attributed_to: lemmy_user, audience: [community.iri])
        let_build(:delete, actor: moderator, object: object)
        let_build(:announce, actor: community, object_iri: delete.iri)

        let(wrapped_json) do
          {
            "@context" => "https://www.w3.org/ns/activitystreams",
            "type"     => "Announce",
            "id"       => announce.iri,
            "actor"    => announce.actor.iri,
            "object"   => JSON.parse(delete.to_json_ld),
          }.to_json
        end

        let(headers) { Ktistec::Signature.sign(announce.actor, "https://test.test/actors/#{actor.username}/inbox", wrapped_json, "application/json") }

        before_each { HTTP::Client.objects << object }

        context "when the delete names no object" do
          let_build(:delete, actor: moderator, object: nil)

          it "returns 400" do
            post "/actors/#{actor.username}/inbox", headers, wrapped_json
            expect(response.status_code).to eq(400)
          end
        end

        context "when the object is not in the database" do
          before_each { object.destroy }

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, wrapped_json
            expect(response.status_code).to eq(200)
          end

          it "makes no outbound requests" do
            post "/actors/#{actor.username}/inbox", headers, wrapped_json
            expect(HTTP::Client.requests).to be_empty
          end
        end

        context "when the community is in the audience but is not followed" do
          it "does not save the Delete activity" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .not_to change { ActivityPub::Activity::Delete.count }
          end

          it "does not delete the object" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .not_to change { object.reload!.deleted_at }
          end

          it "returns 400" do
            post "/actors/#{actor.username}/inbox", headers, wrapped_json
            expect(response.status_code).to eq(400)
          end
        end

        context "when community is in the audience and is followed" do
          let_create!(:follow_relationship, actor: actor, object: community)

          it "does not save the Delete activity" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .not_to change { ActivityPub::Activity::Delete.count }
          end

          it "deletes the object" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .to change { object.reload!.deleted_at }
          end

          context "and the object is special" do
            before_each { object.assign(special: "foobar").save }

            it "deletes the object" do
              expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                .to change { ActivityPub::Object.find(object.iri, include_deleted: true, include_special: true).deleted_at }
            end
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, wrapped_json
            expect(response.status_code).to eq(200)
          end

          it "logs that no matching activity is retrievable from its origin" do
            entries = capture_log("inbox") { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
            expect(entries.select(&.severity.info?).map(&.message)).to have(/relayed delete with no matching delete retrievable from its origin/)
          end

          context "and the Delete is served at its origin" do
            before_each { HTTP::Client.activities << delete }

            it "saves the Delete activity" do
              expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                .to change { ActivityPub::Activity::Delete.count }.by(1)
            end

            it "deletes the object" do
              expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                .to change { object.reload!.deleted_at }
            end

            it "does not log that no matching activity is retrievable from its origin" do
              entries = capture_log("inbox") { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              expect(entries.map(&.message)).not_to have(/relayed delete with no matching delete retrievable from its origin/)
            end

            context "but the served Delete deletes another object" do
              let_create(:object, named: :another, attributed_to: lemmy_user)
              let_build(:delete, named: :served, iri: delete.iri, actor: moderator, object: another)

              before_each { HTTP::Client.activities << served }

              it "does not delete the other object" do
                post "/actors/#{actor.username}/inbox", headers, wrapped_json
                expect(another.reload!.deleted_at).to be_nil
              end
            end

            context "but the served activity is not a Delete" do
              let_build(:like, named: :served, iri: delete.iri, actor: moderator, object: object)

              before_each { HTTP::Client.activities << served }

              it "does not save the served activity" do
                expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                  .not_to change { ActivityPub::Activity::Like.count }
              end
            end
          end

          context "and the moderator is down" do
            before_each { moderator.down! }

            context "and we already cache the Delete" do
              before_each { delete.save }

              it "does not mark the moderator as up" do
                expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                  .not_to change { moderator.reload!.up? }
              end
            end
          end

          context "when the inner activity's actor is local" do
            let_build(:delete, actor: actor, object: object)

            context "but we never sent it (a forgery)" do
              it "does not save the Delete activity" do
                expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                  .not_to change { ActivityPub::Activity::Delete.count }
              end

              it "does not delete the object" do
                expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                  .not_to change { object.reload!.deleted_at }
              end

              it "warns of the forgery" do
                entries = capture_log("inbox") { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                expect(entries.select(&.severity.warn?).map(&.message)).to have(/relayed unknown local activity/)
              end

              it "is successful" do
                post "/actors/#{actor.username}/inbox", headers, wrapped_json
                expect(response.status_code).to eq(200)
              end
            end

            context "and we sent it (an echo)" do
              before_each { delete.save }

              it "logs the echo" do
                entries = capture_log("inbox") { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                expect(entries.select(&.severity.trace?).map(&.message)).to have(/relayed known local activity/)
              end
            end
          end

          context "when the object is local" do
            let_create(:object, attributed_to: actor, audience: [community.iri])

            context "but we never deleted it (a forgery)" do
              it "does not delete the object" do
                expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                  .not_to change { object.reload!.deleted_at }
              end

              it "warns of the forgery" do
                entries = capture_log("inbox") { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                expect(entries.select(&.severity.warn?).map(&.message)).to have(/relayed delete of local object/)
              end

              it "is successful" do
                post "/actors/#{actor.username}/inbox", headers, wrapped_json
                expect(response.status_code).to eq(200)
              end
            end

            context "and we already deleted it" do
              before_each { object.delete! }

              it "notes that the object is already deleted" do
                entries = capture_log("inbox") { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                expect(entries.select(&.severity.trace?).map(&.message)).to have(/relayed delete of already deleted local object/)
              end
            end

            context "and the object is special" do
              before_each { object.assign(special: "foobar").save }

              context "and we already deleted it" do
                before_each { object.delete! }

                it "notes that the object is already deleted" do
                  entries = capture_log("inbox") { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                  expect(entries.select(&.severity.trace?).map(&.message)).to have(/relayed delete of already deleted local object/)
                end
              end
            end
          end

          context "when the inner activity's id is not on its actor's host" do
            let_build(:delete, actor: moderator, object: object, iri: "https://third.test/activities/#{random_string}")

            it "does not save the Delete activity" do
              expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                .not_to change { ActivityPub::Activity::Delete.count }
            end

            it "does not delete the object" do
              expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                .not_to change { object.reload!.deleted_at }
            end

            it "returns 400" do
              post "/actors/#{actor.username}/inbox", headers, wrapped_json
              expect(response.status_code).to eq(400)
            end
          end

          context "and the delete has already been delivered" do
            before_each do
              post "/actors/#{actor.username}/inbox", headers, wrapped_json
            end

            pre_condition { expect(object.reload!.deleted_at).not_to be_nil }

            it "is successful" do
              post "/actors/#{actor.username}/inbox", headers, wrapped_json
              expect(response.status_code).to eq(200)
            end

            it "does not move the deletion timestamp" do
              expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                .not_to change { object.reload!.deleted_at }
            end
          end
        end

        context "when community is in the audience and another local account follows it" do
          let(other_account) { register.actor }
          let_create!(:follow_relationship, named: :other_follow, actor: other_account, object: community)

          pre_condition { expect(Relationship::Social::Follow.find?(actor: actor, object: community)).to be_nil }

          it "deletes the object" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .to change { object.reload!.deleted_at }
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, wrapped_json
            expect(response.status_code).to eq(200)
          end
        end

        context "when the origin check for the object fails transiently" do
          let_create(:object, attributed_to: lemmy_user, audience: [community.iri], iri: "https://lemmy.ml/post/timeout-error")

          it "returns 502" do
            post "/actors/#{actor.username}/inbox", headers, wrapped_json
            expect(JSON.parse(response.body)["msg"]).to eq("relay delete not authorized")
            expect(response.status_code).to eq(502)
          end
        end

        context "when the object is gone at its origin" do
          before_each { HTTP::Client.objects.delete(object.iri) }

          it "deletes the object" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .to change { object.reload!.deleted_at }
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, wrapped_json
            expect(response.status_code).to eq(200)
          end

          context "and the moderator is unresolvable" do
            # the moderator's instance is dead -- not cached, not
            # fetchable. the community's signature is the authentication.
            # resolving the inner actor must not gate the removal.
            before_each { moderator.destroy }

            it "deletes the object" do
              expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                .to change { object.reload!.deleted_at }
            end

            it "is successful" do
              post "/actors/#{actor.username}/inbox", headers, wrapped_json
              expect(response.status_code).to eq(200)
            end

            context "and the inner Delete embeds its actor" do
              let(wrapped_json) do
                {
                  "@context" => "https://www.w3.org/ns/activitystreams",
                  "type"     => "Announce",
                  "id"       => announce.iri,
                  "actor"    => announce.actor.iri,
                  "object"   => JSON.parse(delete.to_json_ld(recursive: true)),
                }.to_json
              end

              pre_condition { expect(JSON.parse(wrapped_json).dig("object", "actor", "id")).to eq(moderator.iri) }

              it "deletes the object" do
                expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                  .to change { object.reload!.deleted_at }
              end

              it "does not save the actor" do
                post "/actors/#{actor.username}/inbox", headers, wrapped_json
                expect(response.status_code).to eq(200)
                expect(ActivityPub::Actor.find?(moderator.iri)).to be_nil
              end
            end
          end
        end

        context "when signed by an unrelated community" do
          let_create(:group, named: :attacker, iri: "https://evil.example/c/attacker", with_keys: true)
          let_build(:announce, actor: attacker, object_iri: delete.iri)
          let_create!(:follow_relationship, actor: actor, object: attacker)

          it "does not save the Delete activity" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .not_to change { ActivityPub::Activity::Delete.count }
          end

          it "does not delete the object" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .not_to change { object.reload!.deleted_at }
          end

          it "returns 400" do
            post "/actors/#{actor.username}/inbox", headers, wrapped_json
            expect(response.status_code).to eq(400)
          end
        end

        context "when the relayer is not a Group" do
          let_create(:actor, named: :person, iri: "https://example.com/users/person", with_keys: true)
          let_create(:object, attributed_to: lemmy_user, audience: [person.iri])
          let_build(:announce, actor: person, object_iri: delete.iri)
          let_create!(:follow_relationship, actor: actor, object: person)

          it "does not save the Delete activity" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .not_to change { ActivityPub::Activity::Delete.count }
          end

          it "does not delete the object" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .not_to change { object.reload!.deleted_at }
          end

          it "returns 400" do
            post "/actors/#{actor.username}/inbox", headers, wrapped_json
            expect(response.status_code).to eq(400)
          end
        end

        context "without the community's signature" do
          let(headers) { HTTP::Headers{"Content-Type" => "application/json"} }

          it "does not save the Delete activity" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .not_to change { ActivityPub::Activity::Delete.count }
          end

          it "does not delete the object" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .not_to change { object.reload!.deleted_at }
          end

          it "returns 400" do
            post "/actors/#{actor.username}/inbox", headers, wrapped_json
            expect(response.status_code).to eq(400)
          end

          context "and the object is not in the database" do
            before_each { object.destroy }

            it "is successful" do
              post "/actors/#{actor.username}/inbox", headers, wrapped_json
              expect(response.status_code).to eq(200)
            end
          end
        end

        context "with the community key as its own document" do
          let_create!(:follow_relationship, actor: actor, object: community)

          let(key_id) { "#{community.iri}/main-key" }

          let(key_document) do
            {
              "@context"     => "https://w3id.org/security/v1",
              "id"           => key_id,
              "owner"        => community.iri,
              "publicKeyPem" => community.pem_public_key,
            }.to_json
          end

          let(headers) do
            Ktistec::Signature.sign(community, "https://test.test/actors/#{actor.username}/inbox", wrapped_json, "application/json").tap do |hdrs|
              hdrs["Signature"] = hdrs["Signature"].gsub(/keyId="[^"]*"/, %Q<keyId="#{key_id}">)
            end
          end

          before_each { HTTP::Client.cache[key_id] = key_document }

          it "retrieves the key document" do
            post "/actors/#{actor.username}/inbox", headers, wrapped_json
            expect(HTTP::Client.requests).to have("GET #{key_id}")
          end

          it "deletes the object" do
            expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
              .to change { object.reload!.deleted_at }
          end

          it "is successful" do
            post "/actors/#{actor.username}/inbox", headers, wrapped_json
            expect(response.status_code).to eq(200)
          end

          context "whose owner is not the announcing community" do
            let_create(:actor, named: :other_owner, iri: "https://lemmy.ml/u/otheruser")

            let(key_document) do
              {
                "@context"     => "https://w3id.org/security/v1",
                "id"           => key_id,
                "owner"        => other_owner.iri,
                "publicKeyPem" => community.pem_public_key,
              }.to_json
            end

            it "retrieves the key document" do
              post "/actors/#{actor.username}/inbox", headers, wrapped_json
              expect(HTTP::Client.requests).to have("GET #{key_id}")
            end

            it "does not save the Delete activity" do
              expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                .not_to change { ActivityPub::Activity::Delete.count }
            end

            it "does not delete the object" do
              expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
                .not_to change { object.reload!.deleted_at }
            end

            it "returns 400" do
              post "/actors/#{actor.username}/inbox", headers, wrapped_json
              expect(response.status_code).to eq(400)
            end
          end
        end
      end

      context "unsupported wrapped activity type" do
        let_build(:follow, actor: lemmy_user, object: actor)
        let_build(:announce, actor: community, object_iri: follow.iri)

        let(wrapped_json) do
          {
            "@context" => "https://www.w3.org/ns/activitystreams",
            "type"     => "Announce",
            "id"       => announce.iri,
            "actor"    => community.iri,
            "object"   => JSON.parse(follow.to_json_ld),
          }.to_json
        end

        before_each do
          HTTP::Client.activities << announce
        end

        it "does not save the inner Follow activity" do
          expect { post "/actors/#{actor.username}/inbox", headers, wrapped_json }
            .not_to change { ActivityPub::Activity::Follow.count }
        end

        it "returns 400" do
          post "/actors/#{actor.username}/inbox", headers, wrapped_json
          expect(response.status_code).to eq(400)
        end
      end

      context "malformed wrapped activity" do
        let_build(:announce, actor: community)

        let(wrapped_json) do
          {
            "@context" => "https://www.w3.org/ns/activitystreams",
            "type"     => "Announce",
            "id"       => announce.iri,
            "actor"    => community.iri,
            "object"   => {
              "type" => "Like",
              # missing required fields like id, actor, object
            },
          }.to_json
        end

        before_each do
          HTTP::Client.activities << announce
        end

        it "returns 400" do
          post "/actors/#{actor.username}/inbox", headers, wrapped_json
          expect(response.status_code).to eq(400)
        end
      end

      context "regular Announce (Mastodon boost)" do
        let_create(:object, attributed_to: other)
        let_build(:announce, actor: other, object: object)

        before_each do
          HTTP::Client.objects << object
          HTTP::Client.activities << announce
        end

        let(json_ld) { announce.to_json_ld }

        it "saves the activity" do
          expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
            .to change { ActivityPub::Activity::Announce.count }.by(1)
        end

        it "is successful" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(response.status_code).to eq(200)
        end
      end
    end

    context "given an activity whose object is a quote authorization" do
      let_build(:quote_authorization, named: :stamp, attributed_to: other)

      before_each do
        HTTP::Client.objects << stamp
        HTTP::Client.activities << activity
      end

      let(json_ld) { activity.to_json_ld }

      context "delivered as a Create" do
        let_build(:create, named: :activity, actor: other, object: stamp)

        it "does not persist the stamp" do
          expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
            .not_to change { ActivityPub::Object::QuoteAuthorization.count }
        end

        it "returns 400" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(response.status_code).to eq(400)
        end
      end

      context "delivered as an Announce" do
        let_build(:announce, named: :activity, actor: other, object: stamp)

        it "does not persist the stamp" do
          expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
            .not_to change { ActivityPub::Object::QuoteAuthorization.count }
        end

        it "returns 400" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(response.status_code).to eq(400)
        end
      end

      context "delivered as a Like" do
        let_build(:like, named: :activity, actor: other, object: stamp)

        it "does not persist the stamp" do
          expect { post "/actors/#{actor.username}/inbox", headers, json_ld }
            .not_to change { ActivityPub::Object::QuoteAuthorization.count }
        end

        it "returns 400" do
          post "/actors/#{actor.username}/inbox", headers, json_ld
          expect(response.status_code).to eq(400)
        end
      end
    end

    context "given a post that references another post" do
      let_build(:actor, named: :author)
      let_build(:note, named: :referenced, attributed_to: author)

      let_build(:note, attributed_to: other)
      let_build(:create, actor: other, object: note, to: [actor.iri])

      let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", create.to_json_ld(true), "application/json") }

      before_each do
        HTTP::Client.actors << author
        HTTP::Client.objects << referenced
      end

      context "as a quote" do
        before_each { HTTP::Client.objects << note.assign(quote_iri: referenced.iri) }

        around_each do |proc|
          previous = Task::Receive.schedule_but_dont_perform
          Task::Receive.schedule_but_dont_perform = true
          begin
            proc.call
          ensure
            Task::Receive.schedule_but_dont_perform = previous
          end
        end

        it "saves the quoted post" do
          expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
            .to change { ActivityPub::Object.count(iri: referenced.iri) }.by(1)
        end

        context "and the quoted post was deleted" do
          before_each { referenced.save.delete! }

          it "accepts the post" do
            post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
            expect(response.status_code).to eq(200)
          end

          it "does not fetch the quoted post" do
            post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
            expect(HTTP::Client.requests).not_to have("GET #{referenced.iri}")
          end
        end

        context "and the quoted post is special" do
          before_each { referenced.assign(special: "foobar").save }

          it "does not fetch the quoted post" do
            post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
            expect(HTTP::Client.requests).not_to have("GET #{referenced.iri}")
          end
        end

        context "and the quoted post's author can't be fetched" do
          before_each { HTTP::Client.actors.delete(author.iri) }

          it "accepts the post" do
            post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
            expect(response.status_code).to eq(200)
          end

          it "does not save the quoted post" do
            post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
            expect(ActivityPub::Object.count(iri: referenced.iri)).to eq(0)
          end

          context "but the author was deleted" do
            before_each { author.save.delete! }

            it "saves the quoted post" do
              expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
                .to change { ActivityPub::Object.count(iri: referenced.iri) }.by(1)
            end
          end
        end

        context "and the quoted post's origin times out" do
          let_build(:note, named: :referenced, attributed_to: author, iri: "https://remote/objects/timeout-error")

          it "accepts the post" do
            post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
            expect(response.status_code).to eq(200)
          end
        end

        context "and the post quotes itself" do
          before_each { HTTP::Client.objects << note.assign(quote_iri: note.iri) }

          it "accepts the post" do
            post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
            expect(response.status_code).to eq(200)
          end
        end

        context "and the quoted post is invalid" do
          let_build(:poll, options: [] of Poll::Option, multiple_choice: false)
          let_build(:question, named: :referenced, attributed_to: author, poll: poll)

          pre_condition { expect(referenced.valid?).to be_false }

          it "accepts the post" do
            post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
            expect(response.status_code).to eq(200)
          end
        end

        context "and the post arrives in an Announce" do
          let_build(:announce, actor: other, object: note, to: [actor.iri])

          let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", announce.to_json_ld(true), "application/json") }

          it "saves the quoted post" do
            expect { post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true) }
              .to change { ActivityPub::Object.count(iri: referenced.iri) }.by(1)
          end

          context "and the post is by the quoted post's author" do
            before_each { HTTP::Client.objects << note.assign(attributed_to: author) }

            pre_condition { expect(ActivityPub::Actor.find?(author.iri)).to be_nil }

            it "accepts the announce" do
              post "/actors/#{actor.username}/inbox", headers, announce.to_json_ld(true)
              expect(response.status_code).to eq(200)
            end
          end
        end

        context "and the post arrives in an Update" do
          let_build(:update, actor: other, object: note, to: [actor.iri])

          let(headers) { Ktistec::Signature.sign(other, "https://test.test/actors/#{actor.username}/inbox", update.to_json_ld(true), "application/json") }

          it "saves the quoted post" do
            expect { post "/actors/#{actor.username}/inbox", headers, update.to_json_ld(true) }
              .to change { ActivityPub::Object.count(iri: referenced.iri) }.by(1)
          end
        end
      end

      context "as a reply" do
        before_each { HTTP::Client.objects << note.assign(in_reply_to_iri: referenced.iri) }

        it "saves the parent" do
          expect { post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true) }
            .to change { ActivityPub::Object.count(iri: referenced.iri) }.by(1)
        end

        context "and the post replies to itself" do
          before_each { HTTP::Client.objects << note.assign(in_reply_to_iri: note.iri) }

          it "accepts the post" do
            post "/actors/#{actor.username}/inbox", headers, create.to_json_ld(true)
            expect(response.status_code).to eq(200)
          end
        end
      end
    end
  end

  describe "GET /actors/:username/inbox" do
    it "returns 401 if not authorized" do
      get "/actors/0/inbox"
      expect(response.status_code).to eq(401)
    end

    context "with authorized" do
      let(actor) { register.actor }
      let(other) { register.actor }

      sign_in(as: actor.username)

      it "returns 404 if not found" do
        get "/actors/0/inbox"
        expect(response.status_code).to eq(404)
      end

      it "returns 403 if not the current account" do
        get "/actors/#{other.username}/inbox"
        expect(response.status_code).to eq(403)
      end

      it "succeeds" do
        get "/actors/#{actor.username}/inbox"
        expect(response.status_code).to eq(200)
      end
    end
  end
end
