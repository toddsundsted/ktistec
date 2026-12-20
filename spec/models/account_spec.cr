require "../../src/models/account"
require "../../src/services/feed/backend/criteria"

require "../spec_helper/base"
require "../spec_helper/factory"

Spectator.describe Account do
  setup_spec

  let(username) { random_username }
  let(password) { random_password }

  subject { described_class.new(username: username, password: password, language: "en").save }

  describe "#password=" do
    it "changes the encrypted_password" do
      expect { subject.password = "foobar" }.to change { subject.encrypted_password }
    end

    it "does not change the encrypted_password if the password is nil" do
      expect { subject.password = nil }.not_to change { subject.encrypted_password }
    end

    it "does not change the encrypted_password if the password is an empty string" do
      expect { subject.password = "" }.not_to change { subject.encrypted_password }
    end
  end

  describe "#encrypted_password" do
    it "returns the encrypted password" do
      expect(subject.encrypted_password).to match(/^\$2a\$[0-9]+\$/)
    end
  end

  describe "#check_password" do
    it "returns true if supplied password is correct" do
      expect(subject.check_password(password)).to be_true
    end

    it "returns false if supplied password is not correct" do
      expect(subject.check_password("foobar")).to be_false
    end
  end

  describe "#pinned_collections" do
    it "defaults to bookmarks, followers, and following" do
      expect(subject.pinned_collections).to eq({
        "Bookmarks" => "/actors/#{username}/bookmarks",
        "Followers" => "/actors/#{username}/followers",
        "Following" => "/actors/#{username}/following",
      })
    end
  end

  describe "#pinned_collections=" do
    it "extracts the path" do
      subject.pinned_collections = {"Thread" => "https://test.test/remote/objects/123/thread"}
      expect(subject.valid?).to be_true
      expect(subject.pinned_collections["Thread"]).to eq("/remote/objects/123/thread")
    end

    it "normalizes the path" do
      subject.pinned_collections = {"Thread" => "/remote/objects/123/../456/thread"}
      expect(subject.valid?).to be_true
      expect(subject.pinned_collections["Thread"]).to eq("/remote/objects/456/thread")
    end
  end

  describe "#feed_order" do
    it "defaults to empty" do
      expect(subject.feed_order).to be_empty
    end

    it "persists the slugs" do
      subject.assign(feed_order: ["robotics", "woodworking"]).save
      expect(subject.reload!.feed_order).to eq(["robotics", "woodworking"])
    end
  end

  describe "#timeline_feed" do
    it "defaults to nil" do
      expect(subject.timeline_feed).to be_nil
    end
  end

  describe "#validate" do
    it "rejects the username as too short" do
      new_account = described_class.new(username: "", password: "")
      expect(new_account.validate["username"]).to eq(["is too short"])
    end

    it "rejects the username as containing invalid characters" do
      new_account = described_class.new(username: "@", password: "")
      expect(new_account.validate["username"]).to eq(["contains invalid characters"])
    end

    it "rejects the username as not unique" do
      new_account = described_class.new(username: subject.username, password: password)
      expect(new_account.validate["username"]).to eq(["must be unique"])
    end

    it "rejects the password as too short" do
      new_account = described_class.new(username: "", password: "a1!")
      expect(new_account.validate["password"]).to eq(["is too short"])
    end

    it "rejects the password as weak" do
      new_account = described_class.new(username: "", password: "abc123")
      expect(new_account.validate["password"]).to eq(["is weak"])
    end

    it "rejects the language if blank" do
      new_account = described_class.new(username: "", password: "", language: "")
      expect(new_account.validate["language"]).to eq(["cannot be blank"])
    end

    it "rejects the language as unsupported" do
      new_account = described_class.new(username: "", password: "", language: "123")
      expect(new_account.validate["language"]).to eq(["is unsupported"])
    end

    it "rejects the timezone as unsupported" do
      new_account = described_class.new(username: "", password: "", timezone: "Foo/Bar")
      expect(new_account.validate["timezone"]).to eq(["is unsupported"])
    end

    it "rejects the default editor as invalid" do
      new_account = described_class.new(username: "", password: "", default_editor: "text/plain")
      expect(new_account.validate["default_editor"]).to eq(["is not a valid editor"])
    end

    it "rejects pinned_collections with blank labels" do
      subject.pinned_collections = {"" => "/path"}
      expect(subject.validate["pinned_collections"]).to eq(["label cannot be blank"])
    end

    it "rejects pinned_collections with blank paths" do
      subject.pinned_collections = {"Label" => ""}
      expect(subject.validate["pinned_collections"]).to eq(["path cannot be blank"])
    end

    it "rejects pinned_collections with paths that are not absolute" do
      subject.pinned_collections = {"Label" => "path"}
      expect(subject.validate["pinned_collections"]).to eq(["path must be absolute"])
    end

    it "rejects pinned_collections with unsupported paths" do
      subject.pinned_collections = {"Label" => "/unsupported/path"}
      expect(subject.validate["pinned_collections"]).to eq(["path must be a supported collection"])
    end

    it "rejects pinned_collections with another user's paths" do
      subject.pinned_collections = {"Label" => "/actors/otheruser/bookmarks"}
      expect(subject.validate["pinned_collections"]).to eq(["path must be a supported collection"])
    end

    it "rejects pinned_collections with missing hashtag" do
      subject.pinned_collections = {"Tag" => "/tags/"}
      expect(subject.validate["pinned_collections"]).to eq(["path must be a supported collection"])
    end

    it "rejects pinned_collections with extra segment" do
      subject.pinned_collections = {"Tag" => "/tags/ruby/extra"}
      expect(subject.validate["pinned_collections"]).to eq(["path must be a supported collection"])
    end

    it "rejects pinned_collections with missing collection" do
      subject.pinned_collections = {"Label" => "/actors/#{username}/"}
      expect(subject.validate["pinned_collections"]).to eq(["path must be a supported collection"])
    end

    it "rejects pinned_collections with extra segment" do
      subject.pinned_collections = {"Label" => "/actors/#{username}/bookmarks/extra"}
      expect(subject.validate["pinned_collections"]).to eq(["path must be a supported collection"])
    end

    it "rejects pinned_collections with another user's feed" do
      subject.pinned_collections = {"Feed" => "/actors/otheruser/feeds/1"}
      expect(subject.validate["pinned_collections"]).to eq(["path must be a supported collection"])
    end

    it "rejects pinned_collections with feed and extra segment" do
      subject.pinned_collections = {"Feed" => "/actors/#{username}/feeds/1/extra"}
      expect(subject.validate["pinned_collections"]).to eq(["path must be a supported collection"])
    end

    it "rejects pinned_collections with another user's label" do
      subject.pinned_collections = {"Label" => "/actors/otheruser/labels/reading"}
      expect(subject.validate["pinned_collections"]).to eq(["path must be a supported collection"])
    end

    it "rejects pinned_collections with label and extra segment" do
      subject.pinned_collections = {"Label" => "/actors/#{username}/labels/reading/extra"}
      expect(subject.validate["pinned_collections"]).to eq(["path must be a supported collection"])
    end

    it "accepts pinned_collections with hashtag" do
      subject.pinned_collections = {"Crystal" => "/tags/crystal"}
      expect(subject.valid?).to be_true
    end

    it "accepts pinned_collections with thread" do
      subject.pinned_collections = {"Thread" => "/remote/objects/123/thread"}
      expect(subject.valid?).to be_true
    end

    it "accepts pinned_collections with collection" do
      subject.pinned_collections = {"Likes" => "/actors/#{username}/likes"}
      expect(subject.valid?).to be_true
    end

    it "accepts pinned_collections with feed" do
      subject.pinned_collections = {"Feed" => "/actors/#{username}/feeds/1"}
      expect(subject.valid?).to be_true
    end

    it "accepts pinned_collections with label" do
      subject.pinned_collections = {"Label" => "/actors/#{username}/labels/reading"}
      expect(subject.valid?).to be_true
    end

    it "accepts pinned_collections with actor" do
      subject.pinned_collections = {"Actor" => "/remote/actors/2"}
      expect(subject.valid?).to be_true
    end

    it "accepts empty pinned_collections" do
      subject.pinned_collections = {} of String => String
      expect(subject.valid?).to be_true
    end

    context "given an actor" do
      let_create(:actor)

      before_each { subject.actor = actor }

      it "rejects an unknown timeline feed" do
        subject.assign(timeline_feed: "unknown")
        expect(subject.validate["timeline_feed"]?).to eq(["is not a published feed"])
      end

      context "and a published feed" do
        let_create(:feed, owner: actor, name: "Feed", draft: false)

        it "accepts it as the timeline feed" do
          subject.assign(timeline_feed: feed.slug)
          expect(subject.validate["timeline_feed"]?).to be_nil
        end

        context "that is the timeline feed" do
          before_each { subject.assign(timeline_feed: feed.slug).save }

          context "and has been deleted" do
            before_each { feed.destroy }

            it "accepts it as the timeline feed" do
              expect(subject.validate["timeline_feed"]?).to be_nil
            end
          end
        end
      end

      context "and another actor's published feed" do
        let_create(:actor, named: other)
        let_create(:feed, owner: other, name: "Feed", draft: false)

        it "rejects it" do
          subject.assign(timeline_feed: feed.slug)
          expect(subject.validate["timeline_feed"]?).to eq(["is not a published feed"])
        end
      end
    end
  end

  context "given an actor to associate with" do
    let_create(:actor)

    describe "#actor=" do
      it "updates the iri" do
        expect { subject.actor = actor }.to change { subject.iri }
      end
    end

    describe "#actor" do
      it "updates the actor" do
        expect { subject.iri = actor.iri }.to change { subject.actor? }
      end
    end

    describe "#save" do
      before_each { subject.actor = actor }

      it "updates the associated actor's public key" do
        expect { subject.save }.to change { actor.pem_public_key }
      end

      it "updates the associated actor's private key" do
        expect { subject.save }.to change { actor.pem_private_key }
      end
    end
  end

  describe "#sessions" do
    it "gets related sessions" do
      expect(subject.sessions).to be_empty
    end
  end

  describe "#revoke_access" do
    context "given sessions" do
      before_each do
        Session.new(subject).save
        Session.new(subject).save
      end

      it "removes every session" do
        expect { subject.revoke_access }.to change { Session.count(account: subject) }.from(2).to(0)
      end
    end

    context "given OAuth access tokens" do
      let_create!(:oauth2_provider_client, named: client)
      let_create!(:oauth2_provider_access_token, named: nil, client: client, account: subject, token: "one")
      let_create!(:oauth2_provider_access_token, named: nil, client: client, account: subject, token: "two")

      it "removes every access token" do
        expect { subject.revoke_access }.to change { OAuth2::Provider::AccessToken.count(account: subject) }.from(2).to(0)
      end
    end

    context "given another account" do
      let(other) { register }

      context "with a session" do
        before_each { Session.new(other).save }

        it "does not remove the session" do
          expect { subject.revoke_access }.not_to change { Session.count(account: other) }.from(1)
        end
      end

      context "with an OAuth access token" do
        let_create!(:oauth2_provider_client, named: client)
        let_create!(:oauth2_provider_access_token, named: nil, client: client, account: other)

        it "does not remove the access token" do
          expect { subject.revoke_access }.not_to change { OAuth2::Provider::AccessToken.count(account: other) }.from(1)
        end
      end
    end
  end

  describe ".monthly_active_accounts_count" do
    let!(actor) { register.actor }

    context "given an activity within the last 30 days" do
      let_create!(:activity, actor: actor, published: 15.days.ago)

      it "returns a count of 1" do
        count = described_class.monthly_active_accounts_count
        expect(count).to eq(1)
      end

      context "that was undone" do
        before_each { activity.undo! }

        it "returns a count of 0" do
          count = described_class.monthly_active_accounts_count
          expect(count).to eq(0)
        end
      end
    end

    context "given an activity older than 30 days" do
      let_create!(:activity, actor: actor, published: 45.days.ago)

      it "returns a count of 0" do
        count = described_class.monthly_active_accounts_count
        expect(count).to eq(0)
      end
    end
  end
end
