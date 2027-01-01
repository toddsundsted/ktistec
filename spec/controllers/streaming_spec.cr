require "../../src/controllers/streaming"
require "../../src/services/feed/backend/criteria"

require "../spec_helper/controller"
require "../spec_helper/factory"

# redefine as public for testing
class StreamingController
  def self.connection_pool(session : Session) : ConnectionPool
    previous_def(session)
  end

  def self.release_connection(session : Session, connection : IO) : Nil
    previous_def(session, connection)
  end

  def self.clear_connection_pools!
    @@sessions_pools.clear
  end
end

Spectator.describe StreamingController do
  setup_spec

  before_each { described_class.clear_connection_pools! }

  # successful requests are tested with HEAD, which runs a route's
  # lookup and returns without subscribing (see `subscribe`).

  describe "GET /stream/everything" do
    it "returns 401 if not authorized" do
      get "/stream/everything"
      expect(response.status_code).to eq(401)
    end
  end

  describe "GET /stream/mentions/:mention" do
    it "returns 401 if not authorized" do
      get "/stream/mentions/mention@example.com"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in

      it "returns 404 if the mention does not exist" do
        get "/stream/mentions/mention@example.com"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "GET /stream/tags/:hashtag" do
    it "returns 401 if not authorized" do
      get "/stream/tags/hashtag"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in

      it "returns 404 if the hashtag does not exist" do
        get "/stream/tags/hashtag"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "GET /stream/objects/:id" do
    it "returns 401 if not authorized" do
      get "/stream/objects/1"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in

      it "returns 404 if the object does not exist" do
        get "/stream/objects/999999"
        expect(response.status_code).to eq(404)
      end

      it "returns 400 if the id is not a number" do
        get "/stream/objects/foobar"
        expect(response.status_code).to eq(400)
      end

      context "given an object" do
        let_create!(:object)

        it "succeeds" do
          head "/stream/objects/#{object.id}"
          expect(response.status_code).to eq(200)
        end

        context "that is deleted" do
          before_each { object.delete! }

          it "succeeds" do
            head "/stream/objects/#{object.id}"
            expect(response.status_code).to eq(200)
          end
        end
      end
    end
  end

  describe "GET /stream/objects/:id/thread" do
    it "returns 401 if not authorized" do
      get "/stream/objects/1/thread"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in

      it "returns 404 if the object does not exist" do
        get "/stream/objects/999999/thread"
        expect(response.status_code).to eq(404)
      end

      it "returns 400 if the id is not a number" do
        get "/stream/objects/foobar/thread"
        expect(response.status_code).to eq(400)
      end

      context "given an object" do
        let_create!(:object)

        it "succeeds" do
          head "/stream/objects/#{object.id}/thread"
          expect(response.status_code).to eq(200)
        end

        context "that is deleted" do
          before_each { object.delete! }

          it "succeeds" do
            head "/stream/objects/#{object.id}/thread"
            expect(response.status_code).to eq(200)
          end
        end

        context "that is special" do
          before_each { object.assign(special: "foobar").save }

          it "returns 404" do
            head "/stream/objects/#{object.id}/thread"
            expect(response.status_code).to eq(404)
          end
        end
      end
    end
  end

  describe "GET /stream/actors/:id" do
    it "returns 401 if not authorized" do
      get "/stream/actors/1"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in

      it "returns 404 if the actor does not exist" do
        get "/stream/actors/999999"
        expect(response.status_code).to eq(404)
      end

      it "returns 400 if the id is not a number" do
        get "/stream/actors/foobar"
        expect(response.status_code).to eq(400)
      end
    end
  end

  describe "GET /stream/actor/homepage" do
    it "returns 401 if not authorized" do
      get "/stream/actor/homepage"
      expect(response.status_code).to eq(401)
    end
  end

  describe "GET /stream/actor/deck" do
    it "returns 401 if not authorized" do
      get "/stream/actor/deck"
      expect(response.status_code).to eq(401)
    end
  end

  describe "GET /stream/feeds/:id" do
    it "returns 401 if not authorized" do
      get "/stream/feeds/robotics"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in

      it "returns 404 if the feed does not exist" do
        get "/stream/feeds/robotics"
        expect(response.status_code).to eq(404)
      end

      context "given another actor's feed" do
        let_create!(:feed, named: other, draft: false)

        it "returns 404" do
          get "/stream/feeds/#{other.slug}"
          expect(response.status_code).to eq(404)
        end
      end
    end
  end

  describe "GET /stream/feeds/:id/preview" do
    it "returns 401 if not authorized" do
      get "/stream/feeds/1/preview"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in

      it "returns 404 if the feed does not exist" do
        get "/stream/feeds/999999/preview"
        expect(response.status_code).to eq(404)
      end

      it "returns 400 if the id is not a number" do
        get "/stream/feeds/foobar/preview"
        expect(response.status_code).to eq(400)
      end

      context "given another actor's feed" do
        let_create!(:feed, named: other)

        it "returns 404" do
          get "/stream/feeds/#{other.id}/preview"
          expect(response.status_code).to eq(404)
        end
      end
    end
  end

  describe ".connection_pool" do
    let(session) { Session.new(register).save }

    it "returns the same pool for the same session" do
      same = Session.find(session.id) # ameba:disable Ktistec/PreferReloadInSpecs
      same.string("key", "value")
      expect(described_class.connection_pool(same)).to be(described_class.connection_pool(session))
    end

    it "returns a different pool for a different session" do
      different = Session.new(session.account).save
      expect(described_class.connection_pool(different)).not_to be(described_class.connection_pool(session))
    end
  end

  describe ".release_connection" do
    let(session) { Session.new(register).save }

    let(connection) { IO::Memory.new }

    before_each { described_class.connection_pool(session).push(connection) }

    it "removes the pool" do
      expect { described_class.release_connection(session, connection) }.to change { described_class.connection_pool(session) }
    end

    context "given another connection in the pool" do
      let(another) { IO::Memory.new }

      before_each { described_class.connection_pool(session).push(another) }

      it "does not remove the pool" do
        expect { described_class.release_connection(session, connection) }.not_to change { described_class.connection_pool(session) }
      end
    end
  end

  describe ".encode_baselines" do
    it "encodes no baselines" do
      expect(described_class.encode_baselines(Hash(Int64, Int64).new)).to be_empty
    end

    it "encodes the baselines" do
      expect(described_class.encode_baselines({1_i64 => 1000_i64, 2_i64 => 2000_i64})).to eq("1:1000,2:2000")
    end
  end

  describe ".decode_baselines" do
    it "decodes an empty value" do
      expect(described_class.decode_baselines("")).to be_empty
    end

    it "decodes valid baselines" do
      expect(described_class.decode_baselines("1:1000,2:2000")).to eq({1_i64 => 1000_i64, 2_i64 => 2000_i64})
    end

    it "ignores invalid baselines" do
      expect(described_class.decode_baselines("1:1000,garbage")).to eq({1_i64 => 1000_i64})
    end
  end

  describe ".pane_advanced?" do
    let_create!(:feed, named: robotics)

    it "returns nil" do
      expect(described_class.pane_advanced?(robotics, nil)).to be_nil
    end

    context "given a post in the feed" do
      let(position) { Time.utc(2026, 1, 2) }

      let_create(:object, named: newer)

      before_each { put_in_feed(robotics, newer, at: position) }

      it "returns the position" do
        expect(described_class.pane_advanced?(robotics, nil)).to eq(position.to_unix_ms)
      end

      context "and a baseline before the position" do
        it "returns the position" do
          expect(described_class.pane_advanced?(robotics, position.to_unix_ms - 1)).to eq(position.to_unix_ms)
        end
      end

      context "and a baseline at the position" do
        it "returns nil" do
          expect(described_class.pane_advanced?(robotics, position.to_unix_ms)).to be_nil
        end
      end

      context "and an earlier post in the feed" do
        let(earlier) { Time.utc(2026, 1, 1) }

        let_create(:object, named: older)

        before_each { put_in_feed(robotics, older, at: earlier) }

        it "returns nil" do
          expect(described_class.pane_advanced?(robotics, position.to_unix_ms)).to be_nil
        end
      end
    end
  end

  describe ".open_deck" do
    let(actor) { register.actor }

    let_create!(:feed, named: robotics, owner: actor)

    let(feeds) { [robotics] }

    let(io) { IO::Memory.new }

    it "seeds the baseline at zero" do
      expect(described_class.open_deck(io, actor, feeds, nil)).to eq({robotics.id.not_nil! => 0_i64})
    end

    context "given a post in the feed" do
      let(position) { Time.utc(2026, 1, 2) }

      let_create(:object)

      before_each { put_in_feed(robotics, object, at: position) }

      context "on a fresh connection" do
        it "seeds the baseline at the position" do
          expect(described_class.open_deck(io, actor, feeds, nil)).to eq({robotics.id.not_nil! => position.to_unix_ms})
        end

        it "emits the baselines as the event id" do
          described_class.open_deck(io, actor, feeds, nil)
          expect(io.to_s).to contain("id: #{robotics.id}:#{position.to_unix_ms}")
        end

        it "does not notify" do
          described_class.open_deck(io, actor, feeds, nil)
          expect(io.to_s).not_to contain("Reload")
        end
      end

      context "on a reconnection at the position" do
        let(resume) { "#{robotics.id}:#{position.to_unix_ms}" }

        it "does not notify" do
          described_class.open_deck(io, actor, feeds, resume)
          expect(io.to_s).to be_empty
        end
      end

      context "on a reconnection before the position" do
        let(resume) { "#{robotics.id}:#{position.to_unix_ms - 1}" }

        it "advances the baseline" do
          expect(described_class.open_deck(io, actor, feeds, resume)).to eq({robotics.id.not_nil! => position.to_unix_ms})
        end

        it "notifies the pane" do
          described_class.open_deck(io, actor, feeds, resume)
          targets = io.to_s.scan(/target="([^"]+)"/).map(&.[1])
          expect(targets).to eq(["feed-#{robotics.id}-refresh"])
        end
      end
    end

    context "given two feeds holding the same post" do
      let(position) { Time.utc(2026, 1, 2) }

      let_create!(:feed, named: woodworking, owner: actor)

      let(feeds) { [robotics, woodworking] }

      let(resume) { "#{robotics.id}:#{position.to_unix_ms - 1},#{woodworking.id}:#{position.to_unix_ms - 1}" }

      let_create(:object)

      before_each do
        put_in_feed(robotics, object, at: position)
        put_in_feed(woodworking, object, at: position)
      end

      it "advances both baselines" do
        expect(described_class.open_deck(io, actor, feeds, resume)).to eq({robotics.id.not_nil! => position.to_unix_ms, woodworking.id.not_nil! => position.to_unix_ms})
      end

      it "notifies both panes" do
        described_class.open_deck(io, actor, feeds, resume)
        targets = io.to_s.scan(/target="([^"]+)"/).map(&.[1])
        expect(targets).to eq(["feed-#{robotics.id}-refresh", "feed-#{woodworking.id}-refresh"])
      end
    end
  end

  describe ".open_feed" do
    let_create!(:feed, named: robotics)

    let(io) { IO::Memory.new }

    it "seeds the baseline at zero" do
      expect(described_class.open_feed(io, robotics, nil)).to eq(0_i64)
    end

    context "given a post in the feed" do
      let(position) { Time.utc(2026, 1, 2) }

      let_create(:object)

      before_each { put_in_feed(robotics, object, at: position) }

      context "on a fresh connection" do
        it "seeds the baseline at the position" do
          expect(described_class.open_feed(io, robotics, nil)).to eq(position.to_unix_ms)
        end

        it "emits the baseline as the event id" do
          described_class.open_feed(io, robotics, nil)
          expect(io.to_s).to contain("id: #{position.to_unix_ms}")
        end

        it "does not notify" do
          described_class.open_feed(io, robotics, nil)
          expect(io.to_s).not_to contain("refresh-posts-message")
        end
      end

      context "on a reconnection at the position" do
        let(resume) { position.to_unix_ms.to_s }

        it "does not notify" do
          described_class.open_feed(io, robotics, resume)
          expect(io.to_s).to be_empty
        end
      end

      context "on a reconnection before the position" do
        let(resume) { (position.to_unix_ms - 1).to_s }

        it "advances the baseline" do
          expect(described_class.open_feed(io, robotics, resume)).to eq(position.to_unix_ms)
        end

        it "notifies" do
          described_class.open_feed(io, robotics, resume)
          targets = io.to_s.scan(/target="([^"]+)"/).map(&.[1])
          expect(targets).to eq(["refresh-posts-message"])
        end
      end
    end
  end

  describe ".replace_actor_icon" do
    let_create(actor)

    subject do
      String.build do |io|
        described_class.replace_actor_icon(io, actor.id)
      end
    end

    it "renders a Turbo Stream action" do
      expect(subject).to eq <<-HTML
      data: \
      <turbo-stream action="replace" targets="img[data-actor-id='#{actor.id}']"><template>#{Ktistec::ViewHelper.actor_icon(actor, "ui avatar image", refreshed: true)}\
      </template></turbo-stream>
      \n
      HTML
    end

    context "given an icon that contains a double-quote" do
      before_each { actor.assign(icon: %(x" onerror="alert(1))).save }

      it "the sanitized attribute payload does not parse back as a new attribute" do
        parsed = XML.parse_html(
          "<div>#{subject}</div>",
          XML::HTMLParserOptions::RECOVER | XML::HTMLParserOptions::NODEFDTD | XML::HTMLParserOptions::NOIMPLIED,
        )
        expect(parsed.xpath_nodes("//img/@onerror")).to be_empty
      end
    end
  end

  describe ".replace_notifications_label" do
    let(account) { register }

    subject do
      String.build do |io|
        described_class.replace_notifications_label(io, account)
      end
    end

    context "given no notifications" do
      it "renders invisible labels" do
        expect(subject).to eq <<-HTML
      data: \
      <turbo-stream action="replace" targets=".ui.menu .mobile-menu-toggle .label"><template>\
      <span class="invisible label"></span>\
      </template></turbo-stream>

      data: \
      <turbo-stream action="replace" targets=".ui.menu .item.notifications .label"><template>\
      <span class="invisible label"></span>\
      </template></turbo-stream>
      \n
      HTML
      end
    end

    context "given a follow notification" do
      let_create!(notification_follow, owner: account.actor)

      it "renders red label with tooltip" do
        expect(subject).to eq <<-HTML
      data: \
      <turbo-stream action="replace" targets=".ui.menu .mobile-menu-toggle .label"><template>\
      <span class="ui mini transitional horizontal circular label red" title="follow 1">1</span>\
      </template></turbo-stream>

      data: \
      <turbo-stream action="replace" targets=".ui.menu .item.notifications .label"><template>\
      <span class="ui mini transitional horizontal circular label red" title="follow 1">1</span>\
      </template></turbo-stream>
      \n
      HTML
      end
    end

    context "given a like notification" do
      let_create!(notification_like, owner: account.actor)

      it "renders orange label with tooltip" do
        expect(subject).to eq <<-HTML
      data: \
      <turbo-stream action="replace" targets=".ui.menu .mobile-menu-toggle .label"><template>\
      <span class="ui mini transitional horizontal circular label orange" title="social 1">1</span>\
      </template></turbo-stream>

      data: \
      <turbo-stream action="replace" targets=".ui.menu .item.notifications .label"><template>\
      <span class="ui mini transitional horizontal circular label orange" title="social 1">1</span>\
      </template></turbo-stream>
      \n
      HTML
      end
    end
  end

  describe ".replace_refresh_posts_message" do
    subject do
      String.build do |io|
        described_class.replace_refresh_posts_message(io)
      end
    end

    it "renders a Turbo Stream action" do
      expect(subject).to eq <<-HTML
      data: \
      <turbo-stream action="replace" target="refresh-posts-message"><template>\
      <div id="refresh-posts-message" class="ui info icon message"><i class="sync icon"></i>\
      <div class="content"><div class="header">There are new posts!</div>\
      <p><a href="" data-turbo-prefetch="false" data-turbo-action="replace">Refresh</a></p>\
      </div></div>\
      </template></turbo-stream>
      \n
      HTML
    end
  end

  describe ".replace_pane_refresh" do
    let(account) { register }

    let_create!(:feed, named: robotics, owner: account.actor)

    subject do
      String.build do |io|
        described_class.replace_pane_refresh(io, account.actor, robotics)
      end
    end

    it "renders a Turbo Stream action" do
      expect(subject).to eq <<-HTML
      data: \
      <turbo-stream action="replace" target="feed-#{robotics.id}-refresh"><template>\
      <div id="feed-#{robotics.id}-refresh" class="pane-refresh">\
      <a class="ui small info icon message" href="/actors/#{account.username}/deck/panes/#{robotics.id}" data-turbo-prefetch="false" data-turbo-frame="feed-#{robotics.id}-pane">\
      <i class="sync icon"></i>\
      <div class="content">\
      <div class="header">There are new posts!</div>\
      <p>Reload this feed</p>\
      </div>\
      </a>\
      </div>\
      </template></turbo-stream>
      \n
      HTML
    end
  end

  describe ".replace_feed_preview" do
    let(account) { register }

    let_create!(:feed, owner: account.actor)

    let(env) { make_env("GET", "/stream/feeds/#{feed.id}/preview") }

    subject do
      String.build do |io|
        described_class.replace_feed_preview(io, env, feed)
      end
    end

    it "renders a Turbo Stream action" do
      expect(subject).to eq <<-HTML
      data: \
      <turbo-stream action="replace" target="feed_preview"><template>\
      <div id="feed_preview" class="ui segment feed-preview">\
      <h3 class="ui header">Preview</h3>\
      <div class="ui text">No matches yet.</div>\
      </div>\
      </template></turbo-stream>
      \n
      HTML
    end

    context "given a post in the feed" do
      let_create!(:object, named: post)
      let_create!(:feed_verdict, named: nil, feed: feed, object: post, included: true)

      before_each { put_in_feed(feed, post) }

      it "renders the post" do
        expect(subject).to contain(%(id="object-#{post.id}"))
      end
    end
  end

  describe ".setup_response" do
    let(method) { "GET" }

    subject do
      String.build do |io|
        env = HTTP::Server::Context.new(HTTP::Request.new(method, "/"), HTTP::Server::Response.new(io))
        described_class.setup_response(env)
      end
    end

    it "sets Content-Type" do
      expect(subject.lines).to have("Content-Type: text/event-stream")
    end

    it "sets Cache-Control" do
      expect(subject.lines).to have("Cache-Control: no-cache")
    end

    it "sets X-Accel-Buffering" do
      expect(subject.lines).to have("X-Accel-Buffering: no")
    end

    context "given a HEAD request" do
      let(method) { "HEAD" }

      it "leaves the headers unwritten" do
        expect(subject).to be_empty
      end
    end
  end

  describe ".stream_action" do
    it "sends the body in a Turbo Stream / Server-Sent Events wrapper" do
      str = String.build do |io|
        described_class.stream_action(io, body: "<br>\n<br>\n<br>", action: "foobar", target: "target", selector: nil)
      end
      expect(str).to eq <<-HTML
      data: \
      <turbo-stream action="foobar" target="target"><template>\
      <br>
      data: <br>
      data: <br>\
      </template></turbo-stream>
      \n
      HTML
    end

    it "sends the body in a Turbo Stream / Server-Sent Events wrapper" do
      str = String.build do |io|
        described_class.stream_action(io, body: "<br>\n<br>\n<br>", action: "foobar", selector: "target", target: nil)
      end
      expect(str).to eq <<-HTML
      data: \
      <turbo-stream action="foobar" targets="target"><template>\
      <br>
      data: <br>
      data: <br>\
      </template></turbo-stream>
      \n
      HTML
    end

    it "sets the id" do
      str = String.build do |io|
        described_class.stream_action(io, body: nil, action: "foobar", id: "xyzzy", target: nil, selector: nil)
      end
      expect(str).to eq <<-HTML
      data: <turbo-stream action="foobar"></turbo-stream>
      id: xyzzy
      \n
      HTML
    end

    it "resets the id" do
      str = String.build do |io|
        described_class.stream_action(io, body: nil, action: "foobar", id: nil, target: nil, selector: nil)
      end
      expect(str).to eq <<-HTML
      data: <turbo-stream action="foobar"></turbo-stream>
      id
      \n
      HTML
    end

    it "splits the body on a bare CR" do
      str = String.build do |io|
        described_class.stream_action(io, body: "<br>\r<br>", action: "foobar", target: nil, selector: nil)
      end
      expect(str).to eq(
        %Q|data: <turbo-stream action="foobar"><template><br>\n| \
        %Q|data: <br></template></turbo-stream>\n| \
        %Q|\n|,
      )
    end

    it "splits the body on CRLF" do
      str = String.build do |io|
        described_class.stream_action(io, body: "<br>\r\n<br>", action: "foobar", target: nil, selector: nil)
      end
      expect(str).to eq(
        %Q|data: <turbo-stream action="foobar"><template><br>\n| \
        %Q|data: <br></template></turbo-stream>\n| \
        %Q|\n|,
      )
    end

    it "replaces invalid UTF-8 in the body" do
      str = String.build do |io|
        described_class.stream_action(io, body: String.new(Bytes[0x61, 0xff, 0x62]), action: "foobar", target: nil, selector: nil)
      end
      expect(str).to eq(
        %Q|data: <turbo-stream action="foobar"><template>a�b</template></turbo-stream>\n| \
        %Q|\n|,
      )
    end
  end
end

Spectator.describe StreamingController::ConnectionPool do
  context "initialization" do
    it "creates a new pool" do
      pool = described_class.new(1)
      expect(pool).to be_a(described_class)
    end
  end

  describe "#capacity" do
    subject { described_class.new(1) }

    it "returns the capacity of the pool" do
      expect(subject.capacity).to eq(1)
    end
  end

  describe "#size" do
    subject { described_class.new(1) }

    it "returns the number of connections in the pool" do
      expect(subject.size).to eq(0)
    end
  end

  describe "#push" do
    subject { described_class.new(2) }

    let(connection) { IO::Memory.new }

    it "adds the connection to the pool" do
      subject.push(connection)
      expect(subject).to contain(connection)
    end

    context "given a pool at capacity" do
      let(old_connection) { IO::Memory.new }

      before_each do
        subject.push(old_connection)
        subject.push(IO::Memory.new)
      end

      pre_condition { expect(subject.size).to eq(2) }

      let(new_connection) { IO::Memory.new }

      it "adds the connection to the pool" do
        subject.push(new_connection)
        expect(subject).to contain(new_connection)
      end

      it "does not change the capacity of the pool" do
        expect { subject.push(new_connection) }.not_to change { subject.capacity }
      end

      it "does not change the size of the pool" do
        expect { subject.push(new_connection) }.not_to change { subject.size }
      end

      context "when a new connection is added" do
        let(removed) { subject.push(new_connection).not_nil! }

        it "removes the oldest connection from the pool" do
          expect(removed).to be(old_connection)
          expect(subject).not_to contain(removed)
        end

        it "closes the removed connection" do
          expect(removed.closed?).to be(true)
        end
      end
    end
  end

  describe "#delete" do
    subject { described_class.new(2) }

    let(connection) { IO::Memory.new }

    before_each { subject.push(connection) }

    pre_condition { expect(subject).to contain(connection) }

    it "removes the connection from the pool" do
      subject.delete(connection)
      expect(subject).not_to contain(connection)
    end

    context "given a pool at capacity" do
      let(other_connection) { IO::Memory.new }
      let(new_connection) { IO::Memory.new }

      before_each { subject.push(other_connection) }

      it "does not make room for a new connection" do
        subject.push(new_connection)
        expect(subject).not_to contain(connection)
      end

      context "when a connection is deleted" do
        before_each { subject.delete(other_connection) }

        it "makes room for a new connection" do
          subject.push(new_connection)
          expect(subject).to contain(connection)
        end
      end
    end
  end
end

Spectator.describe ActivityPub::Object do
  setup_spec

  before_each { Ktistec::Topic.reset! }

  context "given a topic" do
    let_build(:object)
    let(topic) { Ktistec::Topic{object.iri, "foo/bar"} }

    it "updates subjects when thread changes" do
      expect { object.assign(in_reply_to_iri: "https://elsewhere").save }.to change { topic.subjects }.to(["https://elsewhere", "foo/bar"])
    end

    context "given an existing topic" do
      let!(existing) { Ktistec::Topic{"https://elsewhere"} }

      it "updates subjects when thread changes" do
        expect { object.assign(in_reply_to_iri: "https://elsewhere").save }.to change { topic.subjects }.to(["https://elsewhere", "foo/bar"])
      end
    end
  end
end
