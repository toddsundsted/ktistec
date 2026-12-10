require "../../src/controllers/objects"

require "../spec_helper/factory"
require "../spec_helper/controller"
require "../spec_helper/network"

# redefine as public for testing
class ObjectsController
  def self.get_object(env, iri_or_id, **toggles)
    previous_def(env, iri_or_id, **toggles)
  end

  def self.get_object_editable(env, iri_or_id)
    previous_def(env, iri_or_id)
  end

  def self.get_object_approvable(env, iri_or_id)
    previous_def(env, iri_or_id)
  end
end

Spectator.describe ObjectsController do
  setup_spec

  ACCEPT_HTML = HTTP::Headers{"Accept" => "text/vnd.turbo-stream.html, text/html"}
  ACCEPT_JSON = HTTP::Headers{"Accept" => "application/json"}
  FORM_DATA   = HTTP::Headers{"Accept" => "text/vnd.turbo-stream.html, text/html", "Content-Type" => "application/x-www-form-urlencoded"}
  JSON_DATA   = HTTP::Headers{"Accept" => "application/json", "Content-Type" => "application/json"}

  let(actor) { register.actor }

  let(published) { Time.utc(2025, 1, 1, 12, 0, 0) }

  let_create(
    :actor, named: :author,
    iri: "https://nowhere/actor/#{random_string}",
    username: "author",
  )
  let_create(
    :object, named: :visible,
    attributed_to: author,
    published: published,
    visible: true,
    local: true,
  )
  let_create(
    :object, named: :notvisible,
    attributed_to: author,
    published: published,
    visible: false,
    local: true,
  )
  let_create(
    :object, named: :remote,
    attributed_to: author,
    published: published,
    visible: false,
  )
  let_create(
    :object, named: :draft,
    content: "this is a test",
    attributed_to: actor,
    published: nil,
    local: true,
  )
  let_create(
    :object, named: :reply,
    in_reply_to: visible,
    attributed_to: actor,
    published: published,
    local: true,
  )
  let_create(
    :object, named: :special,
    attributed_to: author,
    published: published,
    visible: true,
    local: true,
    special: "foobar",
  )

  describe ".get_object" do
    let(env) { make_env("GET", "/") }

    it "returns visible objects" do
      result = ObjectsController.get_object(env, visible.iri)
      expect(result).to eq(visible)
    end

    it "returns visible reply objects" do
      result = ObjectsController.get_object(env, reply.iri)
      expect(result).to eq(reply)
    end

    context "given a not-visible reply" do
      before_each { reply.assign(visible: false).save }

      it "returns nil for non-visible objects" do
        result = ObjectsController.get_object(env, reply.iri)
        expect(result).to be_nil
      end
    end

    it "returns nil for non-visible objects" do
      result = ObjectsController.get_object(env, notvisible.iri)
      expect(result).to be_nil
    end

    it "returns nil for draft objects" do
      result = ObjectsController.get_object(env, draft.iri)
      expect(result).to be_nil
    end

    context "when authenticated" do
      sign_in

      it "returns visible objects" do
        result = ObjectsController.get_object(env, visible.iri)
        expect(result).to eq(visible)
      end

      it "returns visible reply objects" do
        result = ObjectsController.get_object(env, reply.iri)
        expect(result).to eq(reply)
      end

      context "given a not-visible reply" do
        before_each { reply.assign(visible: false).save }

        it "returns nil for non-visible objects" do
          result = ObjectsController.get_object(env, reply.iri)
          expect(result).to be_nil
        end
      end

      it "returns nil for non-visible objects" do
        result = ObjectsController.get_object(env, notvisible.iri)
        expect(result).to be_nil
      end

      it "returns nil for draft objects" do
        result = ObjectsController.get_object(env, draft.iri)
        expect(result).to be_nil
      end

      context "and account actor is the object owner" do
        before_each do
          notvisible.assign(attributed_to: Global.account.not_nil!.actor).save
          draft.assign(attributed_to: Global.account.not_nil!.actor).save
          reply.assign(attributed_to: Global.account.not_nil!.actor).save
        end

        it "returns non-visible objects owned by the actor" do
          result = ObjectsController.get_object(env, notvisible.iri)
          expect(result).to eq(notvisible)
        end

        it "returns draft objects owned by the actor" do
          result = ObjectsController.get_object(env, draft.iri)
          expect(result).to eq(draft)
        end

        it "returns reply objects owned by the actor" do
          result = ObjectsController.get_object(env, reply.iri)
          expect(result).to eq(reply)
        end
      end

      context "and object is in account actor's inbox" do
        before_each do
          put_in_inbox(owner: Global.account.not_nil!.actor, object: notvisible)
          put_in_inbox(owner: Global.account.not_nil!.actor, object: draft)
          put_in_inbox(owner: Global.account.not_nil!.actor, object: reply)
        end

        it "returns non-visible objects in the actor's inbox" do
          result = ObjectsController.get_object(env, notvisible.iri)
          expect(result).to eq(notvisible)
        end

        it "returns draft objects in the actor's inbox" do
          result = ObjectsController.get_object(env, draft.iri)
          expect(result).to eq(draft)
        end

        it "returns reply objects in the actor's inbox" do
          result = ObjectsController.get_object(env, reply.iri)
          expect(result).to eq(reply)
        end
      end
    end
  end

  describe ".get_object_editable" do
    let(env) { make_env("GET", "/") }

    it "returns nil" do
      result = ObjectsController.get_object_editable(env, visible.iri)
      expect(result).to be_nil
    end

    context "when authenticated" do
      sign_in

      it "returns nil for objects not owned by the account actor" do
        result = ObjectsController.get_object_editable(env, visible.iri)
        expect(result).to be_nil
      end

      context "and account actor is the object owner" do
        before_each do
          visible.assign(attributed_to: Global.account.not_nil!.actor).save
          notvisible.assign(attributed_to: Global.account.not_nil!.actor).save
          draft.assign(attributed_to: Global.account.not_nil!.actor).save
        end

        it "returns visible objects" do
          result = ObjectsController.get_object_editable(env, visible.iri)
          expect(result).to eq(visible)
        end

        it "returns non-visible objects" do
          result = ObjectsController.get_object_editable(env, notvisible.iri)
          expect(result).to eq(notvisible)
        end

        it "returns draft objects" do
          result = ObjectsController.get_object_editable(env, draft.iri)
          expect(result).to eq(draft)
        end
      end
    end
  end

  describe ".get_object_approvable" do
    let(env) { make_env("GET", "/") }

    it "returns nil" do
      result = ObjectsController.get_object_approvable(env, reply.iri)
      expect(result).to be_nil
    end

    context "when authenticated" do
      sign_in

      it "returns nil when user does not own the thread root" do
        result = ObjectsController.get_object_approvable(env, reply.iri)
        expect(result).to be_nil
      end

      context "and user owns the thread root" do
        before_each do
          visible.assign(attributed_to: Global.account.not_nil!.actor).save
        end

        it "returns the reply" do
          result = ObjectsController.get_object_approvable(env, reply.iri)
          expect(result).to eq(reply)
        end

        it "returns nil for objects that are not replies" do
          result = ObjectsController.get_object_approvable(env, visible.iri)
          expect(result).to be_nil
        end
      end
    end
  end

  describe "POST /objects" do
    it "returns 401 if not authorized" do
      post "/objects"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        post "/objects", FORM_DATA, "content="
        expect(response.status_code).to eq(200)
      end

      context "without Turbo Streams" do
        let(form_data) { FORM_DATA.dup.tap { |headers| headers["Accept"] = "text/html" } }

        it "redirects" do
          post "/objects", form_data, "content="
          expect(response.status_code).to eq(302)
        end
      end

      it "succeeds" do
        post "/objects", JSON_DATA, %Q|{"content":""}|
        expect(response.status_code).to eq(201)
      end

      it "creates an object" do
        expect { post "/objects", FORM_DATA, "content=foo+bar" }
          .to change { ActivityPub::Object::Note.count(content: "foo bar", attributed_to_iri: actor.iri) }.by(1)
      end

      it "creates an object" do
        expect { post "/objects", JSON_DATA, %Q|{"content":"foo bar"}| }
          .to change { ActivityPub::Object::Note.count(content: "foo bar", attributed_to_iri: actor.iri) }.by(1)
      end

      it "sets the default media type" do
        post "/objects", FORM_DATA, "content=foo+bar"
        expect(ActivityPub::Object::Note.find(content: "foo bar", attributed_to_iri: actor.iri).source.not_nil!.media_type).to eq("text/html; editor=trix")
      end

      it "sets the default media type" do
        post "/objects", JSON_DATA, %Q|{"content":"foo bar"}|
        expect(ActivityPub::Object::Note.find(content: "foo bar", attributed_to_iri: actor.iri).source.not_nil!.media_type).to eq("text/html; editor=trix")
      end

      context "given a media-type" do
        it "sets the media type" do
          post "/objects", FORM_DATA, "content=foo+bar&media-type=text%2Fmarkdown"
          expect(ActivityPub::Object::Note.all.last.source.not_nil!.media_type).to eq("text/markdown")
        end

        it "sets the media type" do
          post "/objects", JSON_DATA, %Q|{"content":"foo bar","media-type":"text/markdown"}|
          expect(ActivityPub::Object::Note.all.last.source.not_nil!.media_type).to eq("text/markdown")
        end

        it "converts to HTML" do
          post "/objects", FORM_DATA, "content=%23+Heading%0A%0AThis+is+**bold**&media-type=text%2Fmarkdown"
          object = ActivityPub::Object::Note.all.last
          expect(object.content).to match(/<h1>Heading<\/h1>/)
          expect(object.content).to match(/<strong>bold<\/strong>/)
          expect(object.media_type).to eq("text/html")
        end

        it "converts to HTML" do
          post "/objects", JSON_DATA, %Q|{"content":"# Heading\\n\\nThis is **bold**","media-type":"text/markdown"}|
          object = ActivityPub::Object::Note.all.last
          expect(object.content).to match(/<h1>Heading<\/h1>/)
          expect(object.content).to match(/<strong>bold<\/strong>/)
          expect(object.media_type).to eq("text/html")
        end
      end

      context "when validation fails" do
        it "returns 422 if validation fails" do
          post "/objects", FORM_DATA, "content=foo+bar&canonical-path=foo%2Fbar"
          expect(response.status_code).to eq(422)
        end

        it "returns 422 if validation fails" do
          post "/objects", JSON_DATA, %Q|{"content":"foo bar","canonical-path":"foo/bar"}|
          expect(response.status_code).to eq(422)
        end

        it "renders an error message" do
          post "/objects", FORM_DATA, "content=foo+bar&canonical-path=foo%2Fbar"
          expect(XML.parse_html(response.body).xpath_nodes("//div[contains(@class,'error message')]")).not_to be_empty
        end

        it "renders an error message" do
          post "/objects", JSON_DATA, %Q|{"content":"foo bar","canonical-path":"foo/bar"}|
          expect(JSON.parse(response.body)["errors"].as_h).not_to be_empty
        end

        context "given an invalid language" do
          it "returns 422 if validation fails" do
            post "/objects", FORM_DATA, "content=foo+bar&language=invalid"
            expect(response.status_code).to eq(422)
          end

          it "returns 422 if validation fails" do
            post "/objects", JSON_DATA, %Q|{"content":"foo bar","language":"invalid"}|
            expect(response.status_code).to eq(422)
          end

          it "renders an error message" do
            post "/objects", FORM_DATA, "content=foo+bar&language=invalid"
            expect(XML.parse_html(response.body).xpath_nodes("//div[contains(@class,'error message')]")).not_to be_empty
          end

          it "renders an error message" do
            post "/objects", JSON_DATA, %Q|{"content":"foo bar","language":"invalid"}|
            expect(JSON.parse(response.body)["errors"].as_h).not_to be_empty
          end
        end
      end
    end
  end

  describe "GET /objects/:id" do
    it "succeeds" do
      get "/objects/#{visible.uid}", ACCEPT_HTML
      expect(response.status_code).to eq(200)
    end

    it "succeeds" do
      get "/objects/#{visible.uid}", ACCEPT_JSON
      expect(response.status_code).to eq(200)
    end

    it "renders the object" do
      get "/objects/#{visible.uid}", ACCEPT_HTML
      expect(XML.parse_html(response.body).xpath_nodes("//*[contains(@class,'event')]/@id").first).to eq("object-#{visible.id}")
    end

    it "renders the object" do
      get "/objects/#{visible.uid}", ACCEPT_JSON
      expect(JSON.parse(response.body)["id"]).to eq(visible.iri)
    end

    it "includes og:url metadata" do
      get "/objects/#{visible.uid}", ACCEPT_HTML
      expect(response.status_code).to eq(200)
      html = XML.parse_html(response.body)
      og_url = html.xpath_node("//meta[@property='og:url']")
      expect(og_url.try(&.["content"])).to eq(visible.iri)
    end

    it "succeeds with a visible reply" do
      get "/objects/#{reply.uid}", ACCEPT_HTML
      expect(response.status_code).to eq(200)
    end

    it "succeeds with a visible reply" do
      get "/objects/#{reply.uid}", ACCEPT_JSON
      expect(response.status_code).to eq(200)
    end

    context "given a not-visible reply" do
      before_each { reply.assign(visible: false).save }

      it "returns 404" do
        get "/objects/#{reply.uid}"
        expect(response.status_code).to eq(404)
      end
    end

    context "given a special object" do
      before_each { visible.assign(special: "foobar").save }

      it "returns 404" do
        get "/objects/#{visible.uid}", ACCEPT_HTML
        expect(response.status_code).to eq(404)
      end

      it "succeeds" do
        get "/objects/#{visible.uid}", ACCEPT_JSON
        expect(response.status_code).to eq(200)
      end
    end

    it "returns 404 if object is a draft" do
      get "/objects/#{draft.uid}"
      expect(response.status_code).to eq(404)
    end

    it "returns 404 if object is not visible" do
      get "/objects/#{notvisible.uid}"
      expect(response.status_code).to eq(404)
    end

    it "returns 404 if object is remote" do
      get "/objects/#{remote.uid}"
      expect(response.status_code).to eq(404)
    end

    it "returns 404 if object does not exist" do
      get "/objects/000"
      expect(response.status_code).to eq(404)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "redirects if draft" do
        get "/objects/#{draft.uid}"
        expect(response.status_code).to eq(302)
      end

      context "but not the author" do
        before_each { draft.assign(attributed_to: author).save }

        it "returns 404" do
          get "/objects/#{draft.uid}"
          expect(response.status_code).to eq(404)
        end
      end

      context "and it's in the user's inbox" do
        before_each do
          [visible, notvisible, remote].each { |object| put_in_inbox(actor, object) }
        end

        it "succeeds if local" do
          [visible, notvisible].each do |object|
            get "/objects/#{object.uid}", ACCEPT_HTML
            expect(response.status_code).to eq(200)
          end
        end

        it "succeeds if local" do
          [visible, notvisible].each do |object|
            get "/objects/#{object.uid}", ACCEPT_JSON
            expect(response.status_code).to eq(200)
          end
        end

        it "returns 404 if object is remote" do
          get "/objects/#{remote.uid}"
          expect(response.status_code).to eq(404)
        end
      end
    end
  end

  describe "GET /objects/:id/replies" do
    it "succeeds" do
      get "/objects/#{visible.uid}/replies"
      expect(response.status_code).to eq(200)
    end

    it "renders an empty collection" do
      get "/objects/#{visible.uid}/replies"
      expect(JSON.parse(response.body).dig("orderedItems").as_a).to be_empty
    end

    context "with a reply" do
      before_each do
        notvisible.assign(in_reply_to: visible).save
      end

      it "renders an empty collection" do
        get "/objects/#{visible.uid}/replies"
        expect(JSON.parse(response.body).dig("orderedItems").as_a).to be_empty
      end

      context "that is approved" do
        before_each do
          visible.attributed_to.approve(notvisible)
        end

        it "renders an empty collection" do
          get "/objects/#{visible.uid}/replies"
          expect(JSON.parse(response.body).dig("orderedItems").as_a).to be_empty
        end

        context "and is visible" do
          before_each do
            notvisible.assign(visible: true).save
          end

          it "renders the collection" do
            get "/objects/#{visible.uid}/replies"
            expect(JSON.parse(response.body).dig("orderedItems").as_a).to contain_exactly(notvisible.iri)
          end
        end
      end
    end

    it "returns 404 if object is a draft" do
      get "/objects/#{draft.uid}/replies"
      expect(response.status_code).to eq(404)
    end

    it "returns 404 if object is special" do
      get "/objects/#{special.uid}/replies"
      expect(response.status_code).to eq(404)
    end

    it "returns 404 if object is not visible" do
      get "/objects/#{notvisible.uid}/replies"
      expect(response.status_code).to eq(404)
    end

    it "returns 404 if object is remote" do
      get "/objects/#{remote.uid}/replies"
      expect(response.status_code).to eq(404)
    end

    it "returns 404 if object does not exist" do
      get "/objects/000/replies"
      expect(response.status_code).to eq(404)
    end
  end

  describe "GET /objects/:id/thread" do
    it "succeeds" do
      get "/objects/#{visible.uid}/thread", ACCEPT_HTML
      expect(response.status_code).to eq(200)
    end

    it "succeeds" do
      get "/objects/#{visible.uid}/thread", ACCEPT_JSON
      expect(response.status_code).to eq(200)
    end

    it "renders the collection" do
      get "/objects/#{visible.uid}/thread", ACCEPT_HTML
      expect(XML.parse_html(response.body).xpath_nodes("//*[contains(@class,'event')]/@id")).to contain_exactly("object-#{visible.id}")
    end

    it "renders the collection" do
      get "/objects/#{visible.uid}/thread", ACCEPT_JSON
      expect(JSON.parse(response.body).dig("items").as_a.map(&.dig("id"))).to contain_exactly(visible.iri)
    end

    it "returns 404 if object is a draft" do
      get "/objects/#{draft.uid}/thread"
      expect(response.status_code).to eq(404)
    end

    it "returns 404 if object is special" do
      get "/objects/#{special.uid}/thread"
      expect(response.status_code).to eq(404)
    end

    it "returns 404 if object is not visible" do
      get "/objects/#{notvisible.uid}/thread"
      expect(response.status_code).to eq(404)
    end

    it "returns 404 if object is remote" do
      get "/objects/#{remote.uid}/thread"
      expect(response.status_code).to eq(404)
    end

    it "returns 404 if object does not exist" do
      get "/objects/000/thread"
      expect(response.status_code).to eq(404)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "redirects if draft" do
        get "/objects/#{draft.uid}/thread"
        expect(response.status_code).to eq(302)
      end

      context "but not the author" do
        before_each { draft.assign(attributed_to: author).save }

        it "returns 404" do
          get "/objects/#{draft.uid}/thread"
          expect(response.status_code).to eq(404)
        end
      end

      context "and it's in the user's inbox" do
        before_each do
          [visible, notvisible, remote].each { |object| put_in_inbox(actor, object) }
        end

        it "succeeds if local" do
          [visible, notvisible].each do |object|
            get "/objects/#{object.uid}/thread", ACCEPT_HTML
            expect(response.status_code).to eq(200)
          end
        end

        it "succeeds if local" do
          [visible, notvisible].each do |object|
            get "/objects/#{object.uid}/thread", ACCEPT_JSON
            expect(response.status_code).to eq(200)
          end
        end

        it "returns 404 if object is remote" do
          get "/objects/#{remote.uid}/thread"
          expect(response.status_code).to eq(404)
        end
      end
    end

    context "with a reply" do
      before_each do
        notvisible.assign(in_reply_to: visible).save
      end

      it "renders the collection" do
        get "/objects/#{visible.uid}/thread", ACCEPT_HTML
        expect(XML.parse_html(response.body).xpath_nodes("//*[contains(@class,'event')]/@id")).to contain_exactly("object-#{visible.id}")
      end

      it "renders the collection" do
        get "/objects/#{visible.uid}/thread", ACCEPT_JSON
        expect(JSON.parse(response.body).dig("items").as_a.map(&.dig("id"))).to contain_exactly(visible.iri)
      end

      context "that is approved" do
        before_each do
          visible.attributed_to.approve(notvisible)
        end

        it "renders the collection" do
          get "/objects/#{visible.uid}/thread", ACCEPT_HTML
          expect(XML.parse_html(response.body).xpath_nodes("//*[contains(@class,'event')]/@id")).to contain_exactly("object-#{visible.id}")
        end

        it "renders the collection" do
          get "/objects/#{visible.uid}/thread", ACCEPT_JSON
          expect(JSON.parse(response.body).dig("items").as_a.map(&.dig("id"))).to contain_exactly(visible.iri)
        end

        context "and is visible" do
          before_each do
            notvisible.assign(visible: true).save
          end

          it "renders the collection" do
            get "/objects/#{visible.uid}/thread", ACCEPT_HTML
            expect(XML.parse_html(response.body).xpath_nodes("//*[contains(@class,'event')]/@id")).to contain_exactly("object-#{visible.id}", "object-#{notvisible.id}")
          end

          it "renders the collection" do
            get "/objects/#{visible.uid}/thread", ACCEPT_JSON
            expect(JSON.parse(response.body).dig("items").as_a.map(&.dig("id"))).to contain_exactly(visible.iri, notvisible.iri)
          end
        end
      end
    end
  end

  describe "GET /objects/:id/edit" do
    it "returns 401 if not authorized" do
      get "/objects/0/edit"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      context "given a draft post" do
        it "succeeds" do
          get "/objects/#{draft.uid}/edit?editor=optional", ACCEPT_HTML
          expect(response.status_code).to eq(200)
        end

        it "succeeds" do
          get "/objects/#{draft.uid}/edit?editor=optional", ACCEPT_JSON
          expect(response.status_code).to eq(200)
        end

        it "renders a form with the object" do
          get "/objects/#{draft.uid}/edit?editor=optional", ACCEPT_HTML
          expect(XML.parse_html(response.body).xpath_nodes("//form/@id").first).to eq("editor")
        end

        it "renders a button that submits to the outbox path" do
          get "/objects/#{draft.uid}/edit?editor=optional", ACCEPT_HTML
          expect(XML.parse_html(response.body).xpath_nodes("//form[@id]//button[contains(text(),'Publish')]/@formaction").first).to eq("/actors/#{actor.username}/outbox")
        end

        it "renders a button that submits to the object update path" do
          get "/objects/#{draft.uid}/edit?editor=optional", ACCEPT_HTML
          expect(XML.parse_html(response.body).xpath_nodes("//form[@id]//button[contains(text(),'Update')]/@formaction").first).to eq("/objects/#{draft.uid}")
        end

        it "renders a textarea with the draft content" do
          get "/objects/#{draft.uid}/edit?editor=optional", ACCEPT_HTML
          expect(XML.parse_html(response.body).xpath_nodes("//form//textarea[@name='content']/text()").first).to eq("this is a test")
        end

        it "renders the content" do
          get "/objects/#{draft.uid}/edit?editor=optional", ACCEPT_JSON
          expect(JSON.parse(response.body)["content"]).to eq("this is a test")
        end

        context "with a name" do
          before_each { draft.assign(name: "foo bar baz").save }

          it "renders an input with the name" do
            get "/objects/#{draft.uid}/edit?editor=optional", ACCEPT_HTML
            expect(XML.parse_html(response.body).xpath_nodes("//form//input[@name='name']/@value").first).to eq("foo bar baz")
          end

          it "renders the name" do
            get "/objects/#{draft.uid}/edit?editor=optional", ACCEPT_JSON
            expect(JSON.parse(response.body)["name"]).to eq("foo bar baz")
          end
        end

        context "with a summary" do
          before_each { draft.assign(summary: "foo bar baz").save }

          it "renders a textarea with the summary" do
            get "/objects/#{draft.uid}/edit?editor=optional", ACCEPT_HTML
            expect(XML.parse_html(response.body).xpath_nodes("//form//textarea[@name='summary']/text()").first).to eq("foo bar baz")
          end

          it "renders the summary" do
            get "/objects/#{draft.uid}/edit?editor=optional", ACCEPT_JSON
            expect(JSON.parse(response.body)["summary"]).to eq("foo bar baz")
          end
        end

        context "with a canonical path" do
          before_each { draft.assign(canonical_path: "/foo/bar/baz").save }

          it "renders an input with the canonical path" do
            get "/objects/#{draft.uid}/edit?editor=optional", ACCEPT_HTML
            expect(XML.parse_html(response.body).xpath_nodes("//form//input[@name='canonical-path']/@value").first).to eq("/foo/bar/baz")
          end

          it "renders the canonical path" do
            get "/objects/#{draft.uid}/edit?editor=optional", ACCEPT_JSON
            expect(JSON.parse(response.body)["canonical_path"]).to eq("/foo/bar/baz")
          end
        end
      end

      context "given a published post" do
        before_each do
          visible.assign(
            attributed_to: actor,
            content: "foo bar baz",
          ).save
        end

        it "succeeds" do
          get "/objects/#{visible.uid}/edit?editor=optional", ACCEPT_HTML
          expect(response.status_code).to eq(200)
        end

        it "succeeds" do
          get "/objects/#{visible.uid}/edit?editor=optional", ACCEPT_JSON
          expect(response.status_code).to eq(200)
        end

        it "renders a form with the object" do
          get "/objects/#{visible.uid}/edit?editor=optional", ACCEPT_HTML
          expect(XML.parse_html(response.body).xpath_nodes("//form/@id").first).to eq("editor")
        end

        it "renders a button that submits to the outbox path" do
          get "/objects/#{visible.uid}/edit?editor=optional", ACCEPT_HTML
          expect(XML.parse_html(response.body).xpath_nodes("//form[@id]//button[contains(text(),'Update')]/@formaction").first).to eq("/actors/#{actor.username}/outbox")
        end

        it "does not render a button that submits to the object update path" do
          get "/objects/#{visible.uid}/edit?editor=optional", ACCEPT_HTML
          expect(XML.parse_html(response.body).xpath_nodes("//form[@id]//input[contains(@value,'Save')]/@formaction")).to be_empty
        end

        it "renders a textarea with the content" do
          get "/objects/#{visible.uid}/edit?editor=optional", ACCEPT_HTML
          expect(XML.parse_html(response.body).xpath_nodes("//form//textarea[@name='content']/text()").first).to eq("foo bar baz")
        end

        it "renders the content" do
          get "/objects/#{visible.uid}/edit?editor=optional", ACCEPT_JSON
          expect(JSON.parse(response.body)["content"]).to eq("foo bar baz")
        end

        context "with a name" do
          before_each { visible.assign(name: "foo bar baz").save }

          it "renders an input with the name" do
            get "/objects/#{visible.uid}/edit?editor=optional", ACCEPT_HTML
            expect(XML.parse_html(response.body).xpath_nodes("//form//input[@name='name']/@value").first).to eq("foo bar baz")
          end

          it "renders the name" do
            get "/objects/#{visible.uid}/edit?editor=optional", ACCEPT_JSON
            expect(JSON.parse(response.body)["name"]).to eq("foo bar baz")
          end
        end

        context "with a summary" do
          before_each { visible.assign(summary: "foo bar baz").save }

          it "renders a textarea with the summary" do
            get "/objects/#{visible.uid}/edit?editor=optional", ACCEPT_HTML
            expect(XML.parse_html(response.body).xpath_nodes("//form//textarea[@name='summary']/text()").first).to eq("foo bar baz")
          end

          it "renders the summary" do
            get "/objects/#{visible.uid}/edit?editor=optional", ACCEPT_JSON
            expect(JSON.parse(response.body)["summary"]).to eq("foo bar baz")
          end
        end

        context "with a canonical path" do
          before_each { visible.assign(canonical_path: "/foo/bar/baz").save }

          it "renders an input with the canonical path" do
            get "/objects/#{visible.uid}/edit?editor=optional", ACCEPT_HTML
            expect(XML.parse_html(response.body).xpath_nodes("//form//input[@name='canonical-path']/@value").first).to eq("/foo/bar/baz")
          end

          it "renders the canonical path" do
            get "/objects/#{visible.uid}/edit?editor=optional", ACCEPT_JSON
            expect(JSON.parse(response.body)["canonical_path"]).to eq("/foo/bar/baz")
          end
        end
      end

      context "and with no query terms" do
        # it always redirects
        post_condition { expect(response.status_code).to eq(302) }

        context "given a post with rich text content" do
          let(source) do
            ActivityPub::Object::Source.new(
              content: "<div>This is <strong>rich</strong> text content.</div>",
              media_type: "text/html; editor=trix",
            )
          end
          let_create(:object, attributed_to: actor, source: source, local: true)

          it "it redirects to the rich text editor" do
            get "/objects/#{object.uid}/edit", ACCEPT_JSON
            expect(response.headers["Location"]).to eq("/objects/#{object.uid}/edit?editor=rich-text")
          end
        end

        context "given a post with markdown content" do
          let(source) do
            ActivityPub::Object::Source.new(
              content: "# Heading\n\nThis is **markdown** content.",
              media_type: "text/markdown",
            )
          end
          let_create(:object, attributed_to: actor, source: source, local: true)

          it "it redirects to the markdown editor" do
            get "/objects/#{object.uid}/edit", ACCEPT_JSON
            expect(response.headers["Location"]).to eq("/objects/#{object.uid}/edit?editor=markdown")
          end
        end

        context "given a post with no source" do
          let_create(:object, attributed_to: actor, local: true)

          it "it redirects to the rich text editor" do
            get "/objects/#{object.uid}/edit", ACCEPT_JSON
            expect(response.headers["Location"]).to eq("/objects/#{object.uid}/edit?editor=rich-text")
          end
        end

        context "given a post with a name" do
          let_create(:object, name: "Sample Title", attributed_to: actor, local: true)

          it "it includes the optional settings param" do
            get "/objects/#{object.uid}/edit", ACCEPT_JSON
            expect(response.headers["Location"]).to eq("/objects/#{object.uid}/edit?editor=rich-text&editor=optional")
          end
        end

        context "given a post with a summary" do
          let_create(:object, summary: "Sample Summary", attributed_to: actor, local: true)

          it "it includes the optional settings param" do
            get "/objects/#{object.uid}/edit", ACCEPT_JSON
            expect(response.headers["Location"]).to eq("/objects/#{object.uid}/edit?editor=rich-text&editor=optional")
          end
        end

        context "given a post with a canonical path" do
          let_create(:object, canonical_path: "/custom/path", attributed_to: actor, local: true)

          it "it includes the optional settings param" do
            get "/objects/#{object.uid}/edit", ACCEPT_JSON
            expect(response.headers["Location"]).to eq("/objects/#{object.uid}/edit?editor=rich-text&editor=optional")
          end
        end

        context "given a question with a poll" do
          let_build(:poll, options: [Poll::Option.new("Red", 0), Poll::Option.new("Blue", 0)])
          let_create!(:question, named: object, attributed_to: actor, poll: poll, local: true)

          it "it includes the poll editor param" do
            get "/objects/#{object.uid}/edit", ACCEPT_JSON
            expect(response.status_code).to eq(302)
            expect(response.headers["Location"]).to eq("/objects/#{object.uid}/edit?editor=rich-text&editor=poll")
          end
        end
      end

      it "returns 404 if not attributed to actor" do
        [visible, notvisible, remote].each do |object|
          get "/objects/#{object.uid}/edit"
          expect(response.status_code).to eq(404)
        end
      end

      it "returns 404 if object does not exist" do
        get "/objects/000/edit"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "POST /objects/:id" do
    it "returns 401 if not authorized" do
      post "/objects/0"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        post "/objects/#{draft.uid}", FORM_DATA, "content="
        expect(response.status_code).to eq(200)
      end

      context "without Turbo Streams" do
        let(form_data) { FORM_DATA.dup.tap { |headers| headers["Accept"] = "text/html" } }

        it "redirects" do
          post "/objects/#{draft.uid}", form_data, "content="
          expect(response.status_code).to eq(302)
        end
      end

      it "succeeds" do
        post "/objects/#{draft.uid}", JSON_DATA, %Q|{"content":""}|
        expect(response.status_code).to eq(200)
      end

      it "changes the content" do
        expect { post "/objects/#{draft.uid}", FORM_DATA, "content=foo+bar" }
          .to change { draft.reload!.content }
      end

      it "changes the content" do
        expect { post "/objects/#{draft.uid}", JSON_DATA, %Q|{"content":"foo bar"}| }
          .to change { draft.reload!.content }
      end

      it "updates the language" do
        expect { post "/objects/#{draft.uid}", FORM_DATA, "language=fr" }
          .to change { draft.reload!.language }.to("fr")
      end

      it "updates the language" do
        expect { post "/objects/#{draft.uid}", JSON_DATA, %Q|{"language":"fr"}| }
          .to change { draft.reload!.language }.to("fr")
      end

      it "updates the name" do
        expect { post "/objects/#{draft.uid}", FORM_DATA, "name=foo+bar" }
          .to change { draft.reload!.name }
      end

      it "updates the name" do
        expect { post "/objects/#{draft.uid}", JSON_DATA, %Q|{"name":"foo bar"}| }
          .to change { draft.reload!.name }
      end

      it "updates the summary" do
        expect { post "/objects/#{draft.uid}", FORM_DATA, "summary=foo+bar" }
          .to change { draft.reload!.summary }
      end

      it "updates the summary" do
        expect { post "/objects/#{draft.uid}", JSON_DATA, %Q|{"summary":"foo bar"}| }
          .to change { draft.reload!.summary }
      end

      it "updates the canonical path" do
        expect { post "/objects/#{draft.uid}", FORM_DATA, "canonical-path=%2Ffoo%2Fbar" }
          .to change { draft.reload!.canonical_path }
      end

      it "updates the canonical path" do
        expect { post "/objects/#{draft.uid}", JSON_DATA, %Q|{"canonical-path":"/foo/bar"}| }
          .to change { draft.reload!.canonical_path }
      end

      context "when validation fails" do
        it "returns 422 if validation fails" do
          post "/objects/#{draft.uid}", FORM_DATA, "canonical-path=foo%2Fbar"
          expect(response.status_code).to eq(422)
        end

        it "returns 422 if validation fails" do
          post "/objects/#{draft.uid}", JSON_DATA, %Q|{"canonical-path":"foo/bar"}|
          expect(response.status_code).to eq(422)
        end

        it "renders an error message" do
          post "/objects/#{draft.uid}", FORM_DATA, "canonical-path=foo%2Fbar"
          expect(XML.parse_html(response.body).xpath_nodes("//div[contains(@class,'error message')]")).not_to be_empty
        end

        it "renders an error message" do
          post "/objects/#{draft.uid}", JSON_DATA, %Q|{"canonical-path":"foo/bar"}|
          expect(JSON.parse(response.body)["errors"].as_h).not_to be_empty
        end

        context "given an invalid language" do
          it "returns 422 if validation fails" do
            post "/objects/#{draft.uid}", FORM_DATA, "language=invalid"
            expect(response.status_code).to eq(422)
          end

          it "returns 422 if validation fails" do
            post "/objects/#{draft.uid}", JSON_DATA, %Q|{"language":"invalid"}|
            expect(response.status_code).to eq(422)
          end

          it "renders an error message" do
            post "/objects/#{draft.uid}", FORM_DATA, "language=invalid"
            expect(XML.parse_html(response.body).xpath_nodes("//div[contains(@class,'error message')]")).not_to be_empty
          end

          it "renders an error message" do
            post "/objects/#{draft.uid}", JSON_DATA, %Q|{"language":"invalid"}|
            expect(JSON.parse(response.body)["errors"].as_h).not_to be_empty
          end
        end
      end

      context "given an existing private post" do
        let(query) { "content=%3Cdiv%3E%40foo%40bar.baz%3C%2Fdiv%3E&visibility=private&media-type=text%2Fhtml%3B+editor%3Dtrix" }

        before_each { post "/objects/#{draft.uid}", FORM_DATA, query }

        pre_condition do
          expect(draft.reload!.mentions.map(&.name)).to contain_exactly("foo@bar.baz")
          expect(draft.to).to contain_exactly(actor.followers)
          expect(draft.cc).to contain_exactly("https://bar.baz/actors/foo")
        end

        it "updates the addressing" do
          post "/objects/#{draft.uid}", FORM_DATA, query.gsub("visibility=private", "visibility=direct")
          expect(draft.reload!.mentions.map(&.name)).to contain_exactly("foo@bar.baz")
          expect(draft.to).to contain_exactly("https://bar.baz/actors/foo")
          expect(draft.cc).to be_empty
        end
      end

      context "given an existing direct post" do
        let(query) { "content=%3Cdiv%3E%40foo%40bar.baz%3C%2Fdiv%3E&visibility=direct&media-type=text%2Fhtml%3B+editor%3Dtrix" }

        before_each { post "/objects/#{draft.uid}", FORM_DATA, query }

        pre_condition do
          expect(draft.reload!.mentions.map(&.name)).to contain_exactly("foo@bar.baz")
          expect(draft.to).to contain_exactly("https://bar.baz/actors/foo")
          expect(draft.cc).to be_empty
        end

        it "updates the addressing" do
          post "/objects/#{draft.uid}", FORM_DATA, query.gsub("visibility=direct", "visibility=private")
          expect(draft.reload!.mentions.map(&.name)).to contain_exactly("foo@bar.baz")
          expect(draft.to).to contain_exactly(actor.followers)
          expect(draft.cc).to contain_exactly("https://bar.baz/actors/foo")
        end
      end

      it "returns 404 if not a draft" do
        [visible, notvisible, remote].each do |object|
          post "/objects/#{object.uid}"
          expect(response.status_code).to eq(404)
        end
      end

      it "returns 404 if object does not exist" do
        post "/objects/000"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "DELETE /objects/:id" do
    it "returns 401 if not authorized" do
      delete "/objects/0"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        delete "/objects/#{draft.uid}", FORM_DATA
        expect(response.status_code).to eq(302)
      end

      it "succeeds" do
        delete "/objects/#{draft.uid}", JSON_DATA
        expect(response.status_code).to eq(302)
      end

      it "deletes the object" do
        expect { delete "/objects/#{draft.uid}", FORM_DATA }
          .to change { ActivityPub::Object.count(id: draft.id) }.by(-1)
      end

      it "deletes the object" do
        expect { delete "/objects/#{draft.uid}", JSON_DATA }
          .to change { ActivityPub::Object.count(id: draft.id) }.by(-1)
      end

      it "returns 404 if not a draft" do
        [visible, notvisible, remote].each do |object|
          delete "/objects/#{object.uid}"
          expect(response.status_code).to eq(404)
        end
      end

      it "returns 404 if object does not exist" do
        delete "/objects/000"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "GET /remote/objects/:id" do
    it "returns 401 if not authorized" do
      get "/remote/objects/0"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        get "/remote/objects/#{visible.id}", ACCEPT_HTML
        expect(response.status_code).to eq(200)
      end

      it "succeeds" do
        get "/remote/objects/#{visible.id}", ACCEPT_JSON
        expect(response.status_code).to eq(200)
      end

      it "renders the object" do
        get "/remote/objects/#{visible.id}", ACCEPT_HTML
        expect(XML.parse_html(response.body).xpath_nodes("//*[contains(@class,'event')]/@id").first).to eq("object-#{visible.id}")
      end

      it "renders the object" do
        get "/remote/objects/#{visible.id}", ACCEPT_JSON
        expect(JSON.parse(response.body)["id"]).to eq(visible.iri)
      end

      it "returns 404 if object is not visible" do
        get "/remote/objects/#{notvisible.id}"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is remote" do
        get "/remote/objects/#{remote.id}"
        expect(response.status_code).to eq(404)
      end

      context "if remote object is visible" do
        before_each { remote.assign(visible: true).save }

        it "succeeds" do
          get "/remote/objects/#{remote.id}"
          expect(response.status_code).to eq(200)
        end
      end

      it "returns 404 if object does not exist" do
        get "/remote/objects/0"
        expect(response.status_code).to eq(404)
      end

      context "and it's in the user's inbox" do
        before_each do
          [visible, notvisible, remote].each { |object| put_in_inbox(actor, object) }
        end

        it "succeeds" do
          [visible, notvisible, remote].each do |object|
            get "/remote/objects/#{object.id}", ACCEPT_HTML
            expect(response.status_code).to eq(200)
          end
        end

        it "succeeds" do
          [visible, notvisible, remote].each do |object|
            get "/remote/objects/#{object.id}", ACCEPT_JSON
            expect(response.status_code).to eq(200)
          end
        end
      end
    end
  end

  describe "GET /remote/objects/:id/thread" do
    it "returns 401" do
      get "/remote/objects/0/thread"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        get "/remote/objects/#{visible.id}/thread", ACCEPT_HTML
        expect(response.status_code).to eq(200)
      end

      it "succeeds" do
        get "/remote/objects/#{visible.id}/thread", ACCEPT_JSON
        expect(response.status_code).to eq(200)
      end

      it "renders the collection" do
        get "/remote/objects/#{visible.id}/thread", ACCEPT_HTML
        expect(XML.parse_html(response.body).xpath_nodes("//*[contains(@class,'event')]/@id")).to contain_exactly("object-#{visible.id}")
      end

      it "renders the collection" do
        get "/remote/objects/#{visible.id}/thread", ACCEPT_JSON
        expect(JSON.parse(response.body).dig("items").as_a.map(&.dig("id"))).to contain_exactly(visible.iri)
      end

      it "returns 404 if object is not visible" do
        get "/remote/objects/#{notvisible.id}/thread"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is remote" do
        get "/remote/objects/#{remote.id}/thread"
        expect(response.status_code).to eq(404)
      end

      context "if remote object is visible" do
        before_each { remote.assign(visible: true).save }

        it "succeeds" do
          get "/remote/objects/#{remote.id}/thread"
          expect(response.status_code).to eq(200)
        end
      end

      it "returns 404 if object is draft" do
        get "/remote/objects/#{draft.id}/thread"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is special" do
        get "/remote/objects/#{special.id}/thread"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        get "/remote/objects/0/thread"
        expect(response.status_code).to eq(404)
      end

      context "and it's in the user's inbox" do
        before_each do
          [visible, notvisible, remote].each { |object| put_in_inbox(actor, object) }
        end

        it "succeeds" do
          [visible, notvisible, remote].each do |object|
            get "/remote/objects/#{object.id}/thread", ACCEPT_HTML
            expect(response.status_code).to eq(200)
          end
        end

        it "succeeds" do
          [visible, notvisible, remote].each do |object|
            get "/remote/objects/#{object.id}/thread", ACCEPT_JSON
            expect(response.status_code).to eq(200)
          end
        end
      end

      context "with replies" do
        before_each do
          notvisible.assign(in_reply_to: visible).save
        end

        it "renders the collection" do
          get "/remote/objects/#{visible.id}/thread", ACCEPT_HTML
          expect(XML.parse_html(response.body).xpath_nodes("//*[contains(@class,'event')]/@id")).to contain_exactly("object-#{visible.id}", "object-#{notvisible.id}")
        end

        it "renders the collection" do
          get "/remote/objects/#{visible.id}/thread", ACCEPT_JSON
          expect(JSON.parse(response.body).dig("items").as_a.map(&.dig("id"))).to contain_exactly(visible.iri, notvisible.iri)
        end
      end
    end
  end

  describe "GET /remote/objects/:id/thread/analysis" do
    # create enough replies for timeline histogram (needs 2+ objects)
    # and notable branches (needs 5+ objects in a subtree)

    let_create!(:object, named: :branch_root, attributed_to: actor, in_reply_to: visible, published: published + 5.minutes, visible: true)
    let_create!(:object, named: nil, attributed_to: author, in_reply_to: branch_root, published: published + 10.minutes, visible: true)
    let_create!(:object, named: reply2, attributed_to: author, in_reply_to: branch_root, published: published + 15.minutes, visible: true)
    let_create!(:object, named: nil, attributed_to: author, in_reply_to: reply2, published: published + 20.minutes, visible: true)
    let_create!(:object, named: nil, attributed_to: author, in_reply_to: reply2, published: published + 25.minutes, visible: true)
    let_create!(:object, named: nil, attributed_to: author, in_reply_to: reply2, published: published + 30.minutes, visible: true)

    it "returns 401" do
      get "/remote/objects/0/thread/analysis"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        get "/remote/objects/#{visible.id}/thread/analysis", ACCEPT_HTML
        expect(response.status_code).to eq(200)
      end

      it "succeeds" do
        get "/remote/objects/#{visible.id}/thread/analysis", ACCEPT_JSON
        expect(response.status_code).to eq(200)
      end

      it "renders the contributors" do
        get "/remote/objects/#{visible.id}/thread/analysis", ACCEPT_HTML
        expect(XML.parse_html(response.body).xpath_nodes("//div[contains(@class,'contributors')]")).not_to be_empty
      end

      it "renders the contributors" do
        get "/remote/objects/#{visible.id}/thread/analysis", ACCEPT_JSON
        expect(JSON.parse(response.body).dig("contributors").as_a).not_to be_empty
      end

      it "renders the timeline" do
        get "/remote/objects/#{visible.id}/thread/analysis", ACCEPT_HTML
        expect(XML.parse_html(response.body).xpath_nodes("//div[contains(@class,'timeline')]")).not_to be_empty
      end

      it "renders the timeline" do
        get "/remote/objects/#{visible.id}/thread/analysis", ACCEPT_JSON
        expect(JSON.parse(response.body).dig("timeline").as_h).not_to be_empty
      end

      it "renders the branches" do
        get "/remote/objects/#{visible.id}/thread/analysis", ACCEPT_HTML
        expect(XML.parse_html(response.body).xpath_nodes("//div[contains(@class,'branches')]")).not_to be_empty
      end

      it "renders the branches" do
        get "/remote/objects/#{visible.id}/thread/analysis", ACCEPT_JSON
        expect(JSON.parse(response.body).dig("branches").as_a).not_to be_empty
      end

      it "returns 404 if object is not visible" do
        get "/remote/objects/#{notvisible.id}/thread/analysis"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is remote" do
        get "/remote/objects/#{remote.id}/thread/analysis"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is special" do
        get "/remote/objects/#{special.id}/thread/analysis"
        expect(response.status_code).to eq(404)
      end

      context "when thread contains a draft" do
        # create a draft from an author who has no other objects in the thread.
        let_create!(:object, named: nil, in_reply_to: visible, published: nil, local: true)

        it "succeeds" do
          get "/remote/objects/#{visible.id}/thread/analysis"
          expect(response.status_code).to eq(200)
        end
      end
    end
  end

  describe "GET /remote/objects/:id/branch" do
    it "returns 401" do
      get "/remote/objects/0/branch"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        get "/remote/objects/#{visible.id}/branch", ACCEPT_HTML
        expect(response.status_code).to eq(200)
      end

      it "succeeds" do
        get "/remote/objects/#{visible.id}/branch", ACCEPT_JSON
        expect(response.status_code).to eq(200)
      end

      it "renders the collection" do
        get "/remote/objects/#{visible.id}/branch", ACCEPT_HTML
        expect(XML.parse_html(response.body).xpath_nodes("//*[contains(@class,'event')]/@id")).to contain_exactly("object-#{visible.id}")
      end

      it "renders the collection" do
        get "/remote/objects/#{visible.id}/branch", ACCEPT_JSON
        expect(JSON.parse(response.body).dig("items").as_a.map(&.dig("id"))).to contain_exactly(visible.iri)
      end

      it "returns 404 if object is not visible" do
        get "/remote/objects/#{notvisible.id}/branch"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is remote" do
        get "/remote/objects/#{remote.id}/branch"
        expect(response.status_code).to eq(404)
      end

      context "if remote object is visible" do
        before_each { remote.assign(visible: true).save }

        it "succeeds" do
          get "/remote/objects/#{remote.id}/branch"
          expect(response.status_code).to eq(200)
        end
      end

      it "returns 404 if object is draft" do
        get "/remote/objects/#{draft.id}/branch"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is special" do
        get "/remote/objects/#{special.id}/branch"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        get "/remote/objects/0/branch"
        expect(response.status_code).to eq(404)
      end

      context "and it's in the user's inbox" do
        before_each do
          [visible, notvisible, remote].each { |object| put_in_inbox(actor, object) }
        end

        it "succeeds" do
          [visible, notvisible, remote].each do |object|
            get "/remote/objects/#{object.id}/branch", ACCEPT_HTML
            expect(response.status_code).to eq(200)
          end
        end

        it "succeeds" do
          [visible, notvisible, remote].each do |object|
            get "/remote/objects/#{object.id}/branch", ACCEPT_JSON
            expect(response.status_code).to eq(200)
          end
        end
      end

      context "with replies" do
        before_each do
          notvisible.assign(in_reply_to: visible).save
        end

        it "renders the collection" do
          get "/remote/objects/#{visible.id}/branch", ACCEPT_HTML
          expect(XML.parse_html(response.body).xpath_nodes("//*[contains(@class,'event')]/@id")).to contain_exactly("object-#{visible.id}", "object-#{notvisible.id}")
        end

        it "renders the collection" do
          get "/remote/objects/#{visible.id}/branch", ACCEPT_JSON
          expect(JSON.parse(response.body).dig("items").as_a.map(&.dig("id"))).to contain_exactly(visible.iri, notvisible.iri)
        end
      end
    end
  end

  describe "GET /remote/objects/:id/page" do
    it "returns 401" do
      get "/remote/objects/0/page"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        get "/remote/objects/#{visible.id}/page", ACCEPT_HTML
        expect(response.status_code).to eq(200)
      end

      it "succeeds" do
        get "/remote/objects/#{visible.id}/page", ACCEPT_JSON
        expect(response.status_code).to eq(200)
      end

      it "renders the collection" do
        get "/remote/objects/#{visible.id}/page", ACCEPT_HTML
        expect(XML.parse_html(response.body).xpath_nodes("//*[contains(@class,'event')]/@id")).to contain_exactly("object-#{visible.id}")
      end

      it "renders the collection" do
        get "/remote/objects/#{visible.id}/page", ACCEPT_JSON
        expect(JSON.parse(response.body).dig("items").as_a.map(&.dig("id"))).to contain_exactly(visible.iri)
      end

      it "returns 404 if object is not visible" do
        get "/remote/objects/#{notvisible.id}/page"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is remote" do
        get "/remote/objects/#{remote.id}/page"
        expect(response.status_code).to eq(404)
      end

      context "if remote object is visible" do
        before_each { remote.assign(visible: true).save }

        it "succeeds" do
          get "/remote/objects/#{remote.id}/page"
          expect(response.status_code).to eq(200)
        end
      end

      it "returns 404 if object is draft" do
        get "/remote/objects/#{draft.id}/page"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is special" do
        get "/remote/objects/#{special.id}/page"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        get "/remote/objects/0/page"
        expect(response.status_code).to eq(404)
      end

      context "with self-replies" do
        let_create!(:object, named: :reply1, in_reply_to: visible, attributed_to: author, published: published + 2.minutes, visible: true)
        let_create!(:object, named: :reply2, in_reply_to: reply1, attributed_to: author, published: published + 3.minutes, visible: true)

        it "renders self-replies in order" do
          get "/remote/objects/#{visible.id}/page", ACCEPT_HTML
          expect(XML.parse_html(response.body).xpath_nodes("//*[contains(@class,'event')]/@id").map(&.text)).to eq(["object-#{visible.id}", "object-#{reply1.id}", "object-#{reply2.id}"])
        end

        it "renders self-replies in order" do
          get "/remote/objects/#{visible.id}/page", ACCEPT_JSON
          expect(JSON.parse(response.body).dig("items").as_a.map(&.dig("id"))).to eq([visible.iri, reply1.iri, reply2.iri])
        end
      end

      context "with replies from other authors" do
        let_create!(:object, named: :other_reply, in_reply_to: visible, attributed_to: actor, published: published + 1.minute, visible: true)

        it "excludes replies from other authors" do
          get "/remote/objects/#{visible.id}/page", ACCEPT_HTML
          expect(XML.parse_html(response.body).xpath_nodes("//*[contains(@class,'event')]/@id")).to contain_exactly("object-#{visible.id}")
        end

        it "excludes replies from other authors" do
          get "/remote/objects/#{visible.id}/page", ACCEPT_JSON
          expect(JSON.parse(response.body).dig("items").as_a.map(&.dig("id"))).to contain_exactly(visible.iri)
        end
      end
    end
  end

  describe "GET /remote/objects/:id/reply" do
    it "returns 401" do
      get "/remote/objects/0/reply"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        get "/remote/objects/#{visible.id}/reply"
        expect(response.status_code).to eq(200)
      end

      it "renders the object" do
        get "/remote/objects/#{visible.id}/reply", ACCEPT_HTML
        expect(XML.parse_html(response.body).xpath_nodes("//*[contains(@class,'event')]/@id").first).to eq("object-#{visible.id}")
      end

      it "renders the form" do
        get "/remote/objects/#{visible.id}/reply", ACCEPT_HTML
        expect(XML.parse_html(response.body).xpath_nodes("//trix-editor")).not_to be_empty
      end

      let_build(:actor, named: :other, iri: "https://nowhere/", username: "other")
      let_build(:object, named: :parent, attributed_to: other)

      it "prepopulates editor with mentions" do
        get "/remote/objects/#{visible.id}/reply", ACCEPT_HTML
        expect(XML.parse_html(response.body).xpath_nodes("//form//textarea[@name='content']/text()").first).to eq("@author@nowhere ")
      end

      it "returns 404 if object is not visible" do
        get "/remote/objects/#{notvisible.id}/reply"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is remote" do
        get "/remote/objects/#{remote.id}/reply"
        expect(response.status_code).to eq(404)
      end

      context "if remote object is visible" do
        before_each { remote.assign(visible: true).save }

        it "succeeds" do
          get "/remote/objects/#{remote.id}"
          expect(response.status_code).to eq(200)
        end
      end

      it "returns 404 if object is draft" do
        get "/remote/objects/#{draft.id}/reply"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        get "/remote/objects/0/reply"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "GET /remote/objects/:id/quote" do
    it "returns 401" do
      get "/remote/objects/0/quote"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        get "/remote/objects/#{visible.id}/quote"
        expect(response.status_code).to eq(200)
      end

      it "renders the object" do
        get "/remote/objects/#{visible.id}/quote", ACCEPT_HTML
        expect(XML.parse_html(response.body).xpath_nodes("//*[contains(@class,'event')]/@id").first).to eq("object-#{visible.id}")
      end

      it "renders the form" do
        get "/remote/objects/#{visible.id}/quote", ACCEPT_HTML
        expect(XML.parse_html(response.body).xpath_nodes("//trix-editor")).not_to be_empty
      end

      it "returns 404 if object is not visible" do
        get "/remote/objects/#{notvisible.id}/quote"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is remote" do
        get "/remote/objects/#{remote.id}/quote"
        expect(response.status_code).to eq(404)
      end

      context "if remote object is visible" do
        before_each { remote.assign(visible: true).save }

        it "succeeds" do
          get "/remote/objects/#{remote.id}/quote"
          expect(response.status_code).to eq(200)
        end
      end

      it "returns 404 if object is a draft" do
        get "/remote/objects/#{draft.id}/quote"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        get "/remote/objects/0/quote"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "POST /remote/objects/:id/quote" do
    it "returns 401" do
      post "/remote/objects/0/quote"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      def quote_post_path_for(quoted)
        Ktistec::ViewHelper.object_path(ActivityPub::Object.find(quote: quoted))
      end

      it "succeeds" do
        post "/remote/objects/#{visible.id}/quote", FORM_DATA, "content=&quote=#{URI.encode_www_form(visible.iri)}"
        expect(response.status_code).to eq(302)
      end

      it "redirects" do
        post "/remote/objects/#{visible.id}/quote", FORM_DATA, "content=&quote=#{URI.encode_www_form(visible.iri)}"
        expect(response.headers["Location"]).to eq(quote_post_path_for(visible))
      end

      it "succeeds" do
        post "/remote/objects/#{visible.id}/quote", JSON_DATA, %Q|{"content":"","quote":"#{visible.iri}"}|
        expect(response.status_code).to eq(201)
      end

      it "returns the path" do
        post "/remote/objects/#{visible.id}/quote", JSON_DATA, %Q|{"content":"","quote":"#{visible.iri}"}|
        expect(response.headers["Location"]).to eq(quote_post_path_for(visible))
      end

      it "creates a draft object" do
        expect { post "/remote/objects/#{visible.id}/quote", FORM_DATA, "content=&quote=#{URI.encode_www_form(visible.iri)}" }.to change { actor.drafts.size }.by(1)
      end

      it "creates a draft object" do
        expect { post "/remote/objects/#{visible.id}/quote", JSON_DATA, %Q|{"content":"","quote":"#{visible.iri}"}| }.to change { actor.drafts.size }.by(1)
      end

      it "creates a quote request" do
        expect { post "/remote/objects/#{visible.id}/quote", FORM_DATA, "content=&quote=#{URI.encode_www_form(visible.iri)}" }.to change { ActivityPub::Activity::QuoteRequest.count }.by(1)
      end

      it "creates a quote request" do
        expect { post "/remote/objects/#{visible.id}/quote", JSON_DATA, %Q|{"content":"","quote":"#{visible.iri}"}| }.to change { ActivityPub::Activity::QuoteRequest.count }.by(1)
      end

      it "sets the quoted object" do
        post "/remote/objects/#{visible.id}/quote", FORM_DATA, "content=&quote=#{URI.encode_www_form(visible.iri)}"
        expect(ActivityPub::Activity::QuoteRequest.find?(object: visible)).to be_truthy
      end

      it "sets the quoted object" do
        post "/remote/objects/#{visible.id}/quote", JSON_DATA, %Q|{"content":"","quote":"#{visible.iri}"}|
        expect(ActivityPub::Activity::QuoteRequest.find?(object: visible)).to be_truthy
      end

      def quote_request_for(quoted)
        ActivityPub::Activity::QuoteRequest.find(object: quoted)
      end

      it "addresses the quote request" do
        post "/remote/objects/#{visible.id}/quote", FORM_DATA, "content=&quote=#{URI.encode_www_form(visible.iri)}"
        expect(quote_request_for(visible).to).to contain_exactly(visible.attributed_to.iri)
      end

      it "addresses the quote request" do
        post "/remote/objects/#{visible.id}/quote", JSON_DATA, %Q|{"content":"","quote":"#{visible.iri}"}|
        expect(quote_request_for(visible).to).to contain_exactly(visible.attributed_to.iri)
      end

      it "creates a task" do
        post "/remote/objects/#{visible.id}/quote", FORM_DATA, "content=&quote=#{URI.encode_www_form(visible.iri)}"
        expect(Task::DeliverDelayedObject.all.last.object.quote).to eq(visible)
      end

      it "creates a task" do
        post "/remote/objects/#{visible.id}/quote", JSON_DATA, %Q|{"content":"","quote":"#{visible.iri}"}|
        expect(Task::DeliverDelayedObject.all.last.object.quote).to eq(visible)
      end

      context "given a self-quote" do
        let_create(:object, named: :post, attributed_to: actor, published: published, visible: true, local: true)

        it "does not create a quote request" do
          expect { post "/remote/objects/#{post.id}/quote", FORM_DATA, "content=&quote=#{URI.encode_www_form(post.iri)}" }.not_to change { ActivityPub::Activity::QuoteRequest.count }
        end

        it "does not create a quote request" do
          expect { post "/remote/objects/#{post.id}/quote", JSON_DATA, %Q|{"content":"","quote":"#{post.iri}"}| }.not_to change { ActivityPub::Activity::QuoteRequest.count }
        end
      end

      context "given an existing draft quote post" do
        let_create!(:object, named: :post, attributed_to: actor, quote_iri: visible.iri, published: nil, local: true)

        it "does not create a new draft object" do
          expect { post "/remote/objects/#{visible.id}/quote", FORM_DATA, "content=&quote=#{URI.encode_www_form(visible.iri)}&object=#{URI.encode_www_form(post.iri)}" }.not_to change { actor.drafts.size }
        end

        it "does not create a new draft object" do
          expect { post "/remote/objects/#{visible.id}/quote", JSON_DATA, %Q|{"content":"","quote":"#{visible.iri}","object":"#{post.iri}"}| }.not_to change { actor.drafts.size }
        end

        it "updates the existing draft" do
          post "/remote/objects/#{visible.id}/quote", FORM_DATA, "content=updated&quote=#{URI.encode_www_form(visible.iri)}&object=#{URI.encode_www_form(post.iri)}"
          expect(ActivityPub::Object.find(post.id).source.try(&.content)).to eq("updated")
        end

        it "updates the existing draft" do
          post "/remote/objects/#{visible.id}/quote", JSON_DATA, %Q|{"content":"updated","quote":"#{visible.iri}","object":"#{post.iri}"}|
          expect(ActivityPub::Object.find(post.id).source.try(&.content)).to eq("updated")
        end

        context "with an existing quote request" do
          let_create!(:quote_request, actor: actor, object: visible, instrument_iri: post.iri)

          it "returns 422" do
            post "/remote/objects/#{visible.id}/quote", FORM_DATA, "content=&quote=#{URI.encode_www_form(visible.iri)}&object=#{URI.encode_www_form(post.iri)}"
            expect(response.status_code).to eq(422)
          end

          it "returns 422" do
            post "/remote/objects/#{visible.id}/quote", JSON_DATA, %Q|{"content":"","quote":"#{visible.iri}","object":"#{post.iri}"}|
            expect(response.status_code).to eq(422)
          end
        end
      end

      context "given a published quote post" do
        let_create!(:object, named: :post, attributed_to: actor, quote_iri: visible.iri, published: published, visible: true, local: true)

        it "returns 422" do
          post "/remote/objects/#{visible.id}/quote", FORM_DATA, "content=&quote=#{URI.encode_www_form(visible.iri)}&object=#{URI.encode_www_form(post.iri)}"
          expect(response.status_code).to eq(422)
        end

        it "returns 422" do
          post "/remote/objects/#{visible.id}/quote", JSON_DATA, %Q|{"content":"","quote":"#{visible.iri}","object":"#{post.iri}"}|
          expect(response.status_code).to eq(422)
        end
      end

      it "returns 422 if validation fails" do
        post "/remote/objects/#{visible.id}/quote", FORM_DATA, "content=&quote=#{URI.encode_www_form(visible.iri)}&canonical-path=foo%2Fbar"
        expect(response.status_code).to eq(422)
      end

      it "returns 422 if validation fails" do
        post "/remote/objects/#{visible.id}/quote", JSON_DATA, %Q|{"content":"","quote":"#{visible.iri}","canonical-path":"foo/bar"}|
        expect(response.status_code).to eq(422)
      end

      it "renders an error message" do
        post "/remote/objects/#{visible.id}/quote", FORM_DATA, "content=&quote=#{URI.encode_www_form(visible.iri)}&canonical-path=foo%2Fbar"
        expect(XML.parse_html(response.body).xpath_nodes("//div[contains(@class,'error')]")).not_to be_empty
      end

      it "renders an error message" do
        post "/remote/objects/#{visible.id}/quote", JSON_DATA, %Q|{"content":"","quote":"#{visible.iri}","canonical-path":"foo/bar"}|
        expect(JSON.parse(response.body)["errors"].as_h).not_to be_empty
      end

      it "returns 404 if object is not visible" do
        visible.assign(visible: false).save
        post "/remote/objects/#{visible.id}/quote", FORM_DATA, "content=&quote=#{URI.encode_www_form(visible.iri)}"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is not visible" do
        visible.assign(visible: false).save
        post "/remote/objects/#{visible.id}/quote", JSON_DATA, %Q|{"content":"","quote":"#{visible.iri}"}|
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is a draft" do
        post "/remote/objects/#{draft.id}/quote", FORM_DATA, "content="
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is a draft" do
        post "/remote/objects/#{draft.id}/quote", JSON_DATA, %Q|{"content":""}|
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        post "/remote/objects/0/quote", FORM_DATA, "content="
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        post "/remote/objects/0/quote", JSON_DATA, %Q|{"content":""}|
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "GET /remote/objects/:id/fetch/quote" do
    it "returns 401" do
      get "/remote/objects/0/fetch/quote"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      TURBO_FRAME = HTTP::Headers{"Accept" => "text/html", "Turbo-Frame" => "quote-1"}

      let_build(:object, named: :quote)

      before_each do
        visible.assign(quote_iri: quote.iri).save
      end

      it "succeeds" do
        get "/remote/objects/#{visible.id}/fetch/quote", TURBO_FRAME
        expect(response.status_code).to eq(200)
      end

      context "when the quote renders in a frame" do
        before_each do
          HTTP::Client.objects << quote
          HTTP::Client.actors << quote.attributed_to
        end

        it "renders an unscoped frame" do
          get "/remote/objects/#{visible.id}/fetch/quote", HTTP::Headers{"Accept" => "text/html", "Turbo-Frame" => "quote-#{visible.id}"}
          ids = XML.parse_html(response.body).xpath_nodes("//turbo-frame/@id").map(&.text)
          expect(ids).to contain("quote-#{visible.id}")
        end

        it "renders a scoped frame" do
          get "/remote/objects/#{visible.id}/fetch/quote", HTTP::Headers{"Accept" => "text/html", "Turbo-Frame" => "feed-9-quote-#{visible.id}"}
          ids = XML.parse_html(response.body).xpath_nodes("//turbo-frame/@id").map(&.text)
          expect(ids).to contain("feed-9-quote-#{visible.id}")
        end

        it "renders an unscoped frame given any other frame" do
          get "/remote/objects/#{visible.id}/fetch/quote", HTTP::Headers{"Accept" => "text/html", "Turbo-Frame" => "foobarbaz"}
          ids = XML.parse_html(response.body).xpath_nodes("//turbo-frame/@id").map(&.text)
          expect(ids).to contain("quote-#{visible.id}")
        end
      end

      context "when quote is not cached" do
        context "when fetchable" do
          before_each do
            HTTP::Client.objects << quote
            HTTP::Client.actors << quote.attributed_to
          end

          it "dereferences the quoted object" do
            expect { get "/remote/objects/#{visible.id}/fetch/quote" }.to change { ActivityPub::Object.count(iri: quote.iri) }.by(1)
          end

          it "dereferences the attributed_to actor" do
            expect { get "/remote/objects/#{visible.id}/fetch/quote" }.to change { ActivityPub::Actor.count(iri: quote.attributed_to.iri) }.by(1)
          end
        end

        context "when the attributed_to actor is not fetchable" do
          before_each do
            HTTP::Client.objects << quote
          end

          it "renders the frame" do
            get "/remote/objects/#{visible.id}/fetch/quote", TURBO_FRAME
            ids = XML.parse_html(response.body).xpath_nodes("//turbo-frame/@id").map(&.text)
            expect(ids).to contain("quote-#{visible.id}")
          end

          it "returns error message" do
            get "/remote/objects/#{visible.id}/fetch/quote", TURBO_FRAME
            expect(response.body).to contain("Failed to load!")
          end

          it "does not persist the quoted object" do
            expect { get "/remote/objects/#{visible.id}/fetch/quote" }.not_to change { ActivityPub::Object.count(iri: quote.iri) }
          end
        end

        it "succeeds even if dereference fails" do
          get "/remote/objects/#{visible.id}/fetch/quote", TURBO_FRAME
          expect(response.status_code).to eq(200)
        end
      end

      it "returns 404 if object is not visible" do
        get "/remote/objects/#{notvisible.id}/fetch/quote"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is remote" do
        get "/remote/objects/#{remote.id}/fetch/quote"
        expect(response.status_code).to eq(404)
      end

      context "if remote object is visible" do
        before_each { remote.assign(visible: true).save }

        it "succeeds" do
          get "/remote/objects/#{remote.id}/fetch/quote", TURBO_FRAME
          expect(response.status_code).to eq(200)
        end
      end

      it "returns 404 if object is draft" do
        get "/remote/objects/#{draft.id}/fetch/quote"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        get "/remote/objects/0/fetch/quote"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "GET /remote/objects/:id/fetch/quote-authorization" do
    it "returns 401" do
      get "/remote/objects/0/fetch/quote-authorization"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      TURBO_FRAME = HTTP::Headers{"Accept" => "text/html", "Turbo-Frame" => "quote-1"}

      let_create(:actor, named: :quoted_author)
      let_create(:object, named: :quoted_object, attributed_to: quoted_author, published: Time.utc)
      let_create(:object, named: :quoting_object, attributed_to: author, quote: quoted_object, visible: true, published: Time.utc, local: true)

      before_each do
        visible.assign(quote: quoted_object).save
      end

      it "succeeds" do
        get "/remote/objects/#{visible.id}/fetch/quote-authorization", TURBO_FRAME
        expect(response.status_code).to eq(200)
      end

      context "given a quote authorization" do
        let(authorization_iri) { "https://remote/authorizations/#{random_string}" }

        before_each do
          quoting_object.assign(quote_authorization_iri: authorization_iri).save
        end

        it "returns error message" do
          get "/remote/objects/#{quoting_object.id}/fetch/quote-authorization", TURBO_FRAME
          expect(response.status_code).to eq(200)
          expect(response.body).to contain("Failed to fetch authorization.")
        end

        context "that is cached" do
          let_create!(:quote_authorization, iri: authorization_iri, attributed_to: quoted_author)

          it "does not fetch the quote authorization" do
            get "/remote/objects/#{quoting_object.id}/fetch/quote-authorization", TURBO_FRAME
            expect(HTTP::Client.requests).not_to have("GET #{authorization_iri}")
          end
        end

        context "with invalid interacting object" do
          let_build(:quote_decision, interacting_object_iri: "https://wrong/object", interaction_target: quoted_object, decision: "accept")
          let_build(:quote_authorization, quote_decision: quote_decision, iri: authorization_iri, attributed_to: quoted_author)

          before_each do
            HTTP::Client.objects << quote_authorization
          end

          it "returns error message" do
            get "/remote/objects/#{quoting_object.id}/fetch/quote-authorization", TURBO_FRAME
            expect(response.status_code).to eq(200)
            expect(response.body).to contain("Quote authorization does not match.")
          end

          it "does not save the authorization" do
            expect { get "/remote/objects/#{quoting_object.id}/fetch/quote-authorization", TURBO_FRAME }
              .not_to change { ActivityPub::Object::QuoteAuthorization.count(iri: authorization_iri) }
          end
        end

        context "with invalid interaction target" do
          let_build(:quote_decision, interacting_object: quoting_object, interaction_target_iri: "https://wrong/object", decision: "accept")
          let_build(:quote_authorization, quote_decision: quote_decision, iri: authorization_iri, attributed_to: quoted_author)

          before_each do
            HTTP::Client.objects << quote_authorization
          end

          it "returns error message" do
            get "/remote/objects/#{quoting_object.id}/fetch/quote-authorization", TURBO_FRAME
            expect(response.status_code).to eq(200)
            expect(response.body).to contain("Quote authorization does not match.")
          end

          it "does not save the authorization" do
            expect { get "/remote/objects/#{quoting_object.id}/fetch/quote-authorization", TURBO_FRAME }
              .not_to change { ActivityPub::Object::QuoteAuthorization.count(iri: authorization_iri) }
          end
        end

        context "that is valid" do
          let_build(:quote_decision, interacting_object: quoting_object, interaction_target: quoted_object, decision: "accept")
          let_build(:quote_authorization, quote_decision: quote_decision, iri: authorization_iri, attributed_to: quoted_author)

          before_each do
            HTTP::Client.objects << quote_authorization
          end

          it "fetches and saves the quote authorization" do
            expect { get "/remote/objects/#{quoting_object.id}/fetch/quote-authorization", TURBO_FRAME }
              .to change { ActivityPub::Object::QuoteAuthorization.count(iri: authorization_iri) }.by(1)
          end

          it "fetches and saves the quote decision" do
            expect { get "/remote/objects/#{quoting_object.id}/fetch/quote-authorization", TURBO_FRAME }
              .to change { QuoteDecision.count(quote_authorization_iri: authorization_iri) }.by(1)
          end
        end
      end

      it "returns 404 if object is not visible" do
        get "/remote/objects/#{notvisible.id}/fetch/quote-authorization"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is remote" do
        get "/remote/objects/#{remote.id}/fetch/quote-authorization"
        expect(response.status_code).to eq(404)
      end

      context "if remote object is visible" do
        before_each { remote.assign(visible: true).save }

        it "succeeds" do
          get "/remote/objects/#{remote.id}/fetch/quote-authorization", TURBO_FRAME
          expect(response.status_code).to eq(200)
        end
      end

      it "returns 404 if object is a draft" do
        get "/remote/objects/#{draft.id}/fetch/quote-authorization"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        get "/remote/objects/0/fetch/quote-authorization"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "POST /objects/:id/quote/verify" do
    it "returns 401" do
      post "/objects/0/quote/verify"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      alias State = Task::DeliverDelayedObject::State

      let(authorization_iri) { "https://remote/authorizations/#{random_string}" }

      let_create(:actor, named: :quoted_author)
      let_create(:object, named: :quoted_object, attributed_to: quoted_author, published: published)
      let_create!(:object, named: :quote_post, attributed_to: actor, quote: quoted_object, published: nil, local: true)
      let_create!(:quote_request, named: :request, actor: actor, object: quoted_object, instrument: quote_post)
      let_create!(:accept, object: request, actor: quoted_author, result_iri: authorization_iri)
      let(state) { State.new(State::Reason::PendingQuoteAuthorization, State::PendingQuoteAuthorizationContext.new(request.iri)) }
      let_create!(:deliver_delayed_object_task, actor: actor, object: quote_post, state: state)

      pre_condition { expect(request.status.authorization_unresolved?).to be_true }

      it "does not publish the post" do
        expect { post "/objects/#{quote_post.uid}/quote/verify" }.not_to change { ActivityPub::Object.find(quote_post.id).published }
      end

      context "given an authorization" do
        let_build(:quote_decision, named: :decision, interacting_object: quote_post, interaction_target: quoted_object, decision: "accept")
        let_build(:quote_authorization, named: :authorization, quote_decision: decision, iri: authorization_iri, attributed_to: quoted_author)

        before_each { HTTP::Client.objects << authorization }

        it "publishes the post" do
          expect { post "/objects/#{quote_post.uid}/quote/verify" }.to change { ActivityPub::Object.find(quote_post.id).published }
        end

        it "applies the authorization" do
          expect { post "/objects/#{quote_post.uid}/quote/verify" }.to change { ActivityPub::Object.find(quote_post.id).quote_authorization_iri }.to(authorization_iri)
        end

        it "suceeds" do
          post "/objects/#{quote_post.uid}/quote/verify"
          expect(response.status_code).to eq(302)
        end
      end
    end
  end

  describe "POST /remote/objects/:id/approve" do
    it "returns 401" do
      post "/remote/objects/0/approve"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      before_each do
        visible.assign(attributed_to: actor).save
        actor.unapprove(reply)
      end

      it "succeeds" do
        post "/remote/objects/#{reply.id}/approve"
        expect(response.status_code).to eq(302)
      end

      it "approves the object" do
        expect { post "/remote/objects/#{reply.id}/approve" }
          .to change { reply.approved_by?(actor) }
      end

      context "but it's already approved" do
        before_each { actor.approve(reply) }

        it "returns 400" do
          post "/remote/objects/#{reply.id}/approve"
          expect(response.status_code).to eq(400)
        end
      end

      it "returns 404 if object does not exist" do
        post "/remote/objects/0/approve"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is not a reply" do
        post "/remote/objects/#{visible.id}/approve"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 when user does not own the thread root" do
        post "/remote/objects/#{remote.id}/approve"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "POST /remote/objects/:id/unapprove" do
    it "returns 401" do
      post "/remote/objects/0/unapprove"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      before_each do
        visible.assign(attributed_to: actor).save
        actor.approve(reply)
      end

      it "succeeds" do
        post "/remote/objects/#{reply.id}/unapprove"
        expect(response.status_code).to eq(302)
      end

      it "unapproves the object" do
        expect { post "/remote/objects/#{reply.id}/unapprove" }
          .to change { reply.approved_by?(actor) }
      end

      context "but it's already unapproved" do
        before_each { actor.unapprove(reply) }

        it "returns 400" do
          post "/remote/objects/#{reply.id}/unapprove"
          expect(response.status_code).to eq(400)
        end
      end

      it "returns 404 if object does not exist" do
        post "/remote/objects/0/unapprove"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is not a reply" do
        post "/remote/objects/#{visible.id}/unapprove"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 when user does not own the thread root" do
        post "/remote/objects/#{remote.id}/unapprove"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "POST /remote/objects/:id/block" do
    before_each { remote.assign(blocked_at: nil).save }

    it "returns 401" do
      post "/remote/objects/0/block"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        post "/remote/objects/#{remote.id}/block"
        expect(response.status_code).to eq(302)
      end

      it "blocks the object" do
        expect { post "/remote/objects/#{remote.id}/block" }
          .to change { remote.reload!.blocked? }
      end

      it "returns 404 if object does not exist" do
        post "/remote/objects/999999/block"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "POST /remote/objects/:id/unblock" do
    before_each { remote.assign(blocked_at: Time.utc).save }

    it "returns 401" do
      post "/remote/objects/0/unblock"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        post "/remote/objects/#{remote.id}/unblock"
        expect(response.status_code).to eq(302)
      end

      it "unblocks the object" do
        expect { post "/remote/objects/#{remote.id}/unblock" }
          .to change { remote.reload!.blocked? }
      end

      it "returns 404 if object does not exist" do
        post "/remote/objects/999999/unblock"
        expect(response.status_code).to eq(404)
      end
    end
  end

  let(body) { XML.parse_html(response.body) }

  TURBO_FRAME = HTTP::Headers{"Accept" => "text/html", "Turbo-Frame" => "thread_page_thread_controls"}

  describe "POST /remote/objects/:id/follow" do
    it "returns 401" do
      post "/remote/objects/0/follow"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        post "/remote/objects/#{visible.id}/follow"
        expect(response.status_code).to eq(302)
      end

      it "follows the thread" do
        post "/remote/objects/#{visible.id}/follow"
        expect(Relationship::Content::Follow::Thread.all.map(&.thread)).to contain_exactly(visible.iri)
      end

      it "begins fetching the thread" do
        post "/remote/objects/#{visible.id}/follow"
        expect(Task::Fetch::Thread.all.map(&.thread)).to contain_exactly(visible.iri)
      end

      context "within a turbo-frame" do
        it "succeeds" do
          post "/remote/objects/#{visible.id}/follow", TURBO_FRAME
          expect(response.status_code).to eq(200)
        end
      end

      context "given a reply" do
        let_create!(:object, named: :reply, in_reply_to: visible)

        before_each { put_in_inbox(owner: actor, object: reply) }

        it "succeeds" do
          post "/remote/objects/#{reply.id}/follow"
          expect(response.status_code).to eq(302)
        end

        it "follows the thread" do
          post "/remote/objects/#{reply.id}/follow"
          expect(Relationship::Content::Follow::Thread.all.map(&.thread)).to contain_exactly(visible.iri)
        end

        it "begins fetching the thread" do
          post "/remote/objects/#{reply.id}/follow"
          expect(Task::Fetch::Thread.all.map(&.thread)).to contain_exactly(visible.iri)
        end
      end

      context "given an existing follow and fetch" do
        let_create!(:follow_thread_relationship, actor: actor, thread: visible.thread)
        let_create!(:fetch_thread_task, source: actor, thread: visible.thread)

        it "succeeds" do
          post "/remote/objects/#{visible.id}/follow"
          expect(response.status_code).to eq(302)
        end

        it "does not change the count of follow relationships" do
          expect { post "/remote/objects/#{visible.id}/follow" }
            .not_to change { Relationship::Content::Follow::Thread.count(thread: visible.iri) }
        end

        it "does not change the count of fetch tasks" do
          expect { post "/remote/objects/#{visible.id}/follow" }
            .not_to change { Task::Fetch::Thread.count(thread: visible.iri) }
        end

        context "where the fetch is complete but has failed" do
          before_each { fetch_thread_task.assign(complete: true, backtrace: ["error"]).save }

          it "clears the backtrace" do
            expect { post "/remote/objects/#{visible.id}/follow" }.to change { fetch_thread_task.reload!.backtrace }.to(nil)
          end
        end
      end

      it "returns 404 if object is draft" do
        post "/remote/objects/#{draft.id}/follow"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is special" do
        post "/remote/objects/#{special.id}/follow"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        post "/remote/objects/999999/follow"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "POST /remote/objects/:id/unfollow" do
    it "returns 401" do
      post "/remote/objects/0/unfollow"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        post "/remote/objects/#{visible.id}/unfollow"
        expect(response.status_code).to eq(302)
      end

      context "within a turbo-frame" do
        it "succeeds" do
          post "/remote/objects/#{visible.id}/unfollow", TURBO_FRAME
          expect(response.status_code).to eq(200)
        end
      end

      context "given a follow and fetch" do
        let_create(:object, named: :reply, in_reply_to: visible)
        let_create!(:follow_thread_relationship, actor: actor, thread: reply.thread)
        let_create!(:fetch_thread_task, source: actor, thread: reply.thread)

        it "succeeds" do
          post "/remote/objects/#{visible.id}/unfollow"
          expect(response.status_code).to eq(302)
        end

        it "unfollows the thread" do
          post "/remote/objects/#{visible.id}/unfollow"
          expect(Relationship::Content::Follow::Thread.all.map(&.thread)).to be_empty
        end

        it "stops fetching the thread" do
          post "/remote/objects/#{visible.id}/unfollow"
          expect(Task::Fetch::Thread.where(complete: true).map(&.thread)).to contain_exactly(visible.iri)
        end

        context "within a turbo-frame" do
          it "succeeds" do
            post "/remote/objects/#{visible.id}/unfollow", TURBO_FRAME
            expect(response.status_code).to eq(200)
          end
        end

        context "given a reply" do
          let_create!(:object, named: :reply, in_reply_to: visible)

          before_each { put_in_inbox(owner: actor, object: reply) }

          it "succeeds" do
            post "/remote/objects/#{reply.id}/unfollow"
            expect(response.status_code).to eq(302)
          end

          it "unfollows the root object of the thread" do
            post "/remote/objects/#{reply.id}/unfollow"
            expect(Relationship::Content::Follow::Thread.all.map(&.thread)).to be_empty
          end

          it "stops fetching the root object of the thread" do
            post "/remote/objects/#{reply.id}/unfollow"
            expect(Task::Fetch::Thread.where(complete: true).map(&.thread)).to contain_exactly(visible.iri)
          end

          context "within a turbo-frame" do
            it "succeeds" do
              post "/remote/objects/#{reply.id}/unfollow", TURBO_FRAME
              expect(response.status_code).to eq(200)
            end
          end
        end
      end

      it "returns 404 if object is draft" do
        post "/remote/objects/#{draft.id}/unfollow"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is special" do
        post "/remote/objects/#{special.id}/unfollow"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        post "/remote/objects/999999/unfollow"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "GET /remote/objects/:id/labels" do
    it "returns 401 if not authorized" do
      get "/remote/objects/0/labels", ACCEPT_HTML
      expect(response.status_code).to eq(401)
    end

    it "returns 401 if not authorized" do
      get "/remote/objects/0/labels", ACCEPT_JSON
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      let(textarea) { XML.parse_html(response.body).xpath_nodes("//form//textarea[@name='labels']").first }

      it "succeeds" do
        get "/remote/objects/#{visible.id}/labels", ACCEPT_HTML
        expect(response.status_code).to eq(200)
      end

      it "succeeds" do
        get "/remote/objects/#{visible.id}/labels", ACCEPT_JSON
        expect(response.status_code).to eq(200)
      end

      it "renders the object" do
        get "/remote/objects/#{visible.id}/labels", ACCEPT_HTML
        expect(XML.parse_html(response.body).xpath_nodes("//*[contains(@class,'event')]/@id").first).to eq("object-#{visible.id}")
      end

      it "renders the object" do
        get "/remote/objects/#{visible.id}/labels", ACCEPT_JSON
        expect(JSON.parse(response.body)["object"]).to eq(visible.iri)
      end

      it "focuses the form" do
        get "/remote/objects/#{visible.id}/labels", ACCEPT_HTML
        expect(textarea["autofocus"]?).not_to be_nil
      end

      context "given labels" do
        let_create!(:label, named: :one, owner: actor, subject: visible, name: "foo")
        let_create!(:label, named: :two, owner: actor, subject: visible, name: "bar")

        it "populates the form with the labels" do
          get "/remote/objects/#{visible.id}/labels", ACCEPT_HTML
          expect(textarea.text).to eq("foo\nbar")
        end

        it "returns the labels" do
          get "/remote/objects/#{visible.id}/labels", ACCEPT_JSON
          expect(JSON.parse(response.body)["labels"]).to eq("foo\nbar")
        end

        context "and a label owned by another actor" do
          let_create(:actor, named: :other)
          let_create!(:label, named: :three, owner: other, subject: visible, name: "baz")

          it "does not populate the form with that label" do
            get "/remote/objects/#{visible.id}/labels", ACCEPT_HTML
            expect(textarea.text).to eq("foo\nbar")
          end

          it "does not return that label" do
            get "/remote/objects/#{visible.id}/labels", ACCEPT_JSON
            expect(JSON.parse(response.body)["labels"]).to eq("foo\nbar")
          end
        end

        context "and a label on another object" do
          let_create!(:label, named: :three, owner: actor, subject: remote, name: "baz")

          it "does not populate the form with that label" do
            get "/remote/objects/#{visible.id}/labels", ACCEPT_HTML
            expect(textarea.text).to eq("foo\nbar")
          end

          it "does not return that label" do
            get "/remote/objects/#{visible.id}/labels", ACCEPT_JSON
            expect(JSON.parse(response.body)["labels"]).to eq("foo\nbar")
          end
        end
      end

      it "returns 404 if the user can't view the object" do
        get "/remote/objects/#{notvisible.id}/labels", ACCEPT_HTML
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if the user can't view the object" do
        get "/remote/objects/#{notvisible.id}/labels", ACCEPT_JSON
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is draft" do
        get "/remote/objects/#{draft.id}/labels", ACCEPT_HTML
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is draft" do
        get "/remote/objects/#{draft.id}/labels", ACCEPT_JSON
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        get "/remote/objects/999999/labels", ACCEPT_HTML
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        get "/remote/objects/999999/labels", ACCEPT_JSON
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "POST /remote/objects/:id/labels" do
    it "returns 401 if not authorized" do
      post "/remote/objects/0/labels", FORM_DATA, "labels=foo"
      expect(response.status_code).to eq(401)
    end

    it "returns 401 if not authorized" do
      post "/remote/objects/0/labels", JSON_DATA, %({"labels":"foo"})
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      def label_names
        Tag::Label.where(owner: actor, subject: visible).map(&.name)
      end

      def post_form(text)
        post "/remote/objects/#{visible.id}/labels", FORM_DATA, URI::Params.encode({"labels" => text})
      end

      def post_json(text)
        post "/remote/objects/#{visible.id}/labels", JSON_DATA, {"labels" => text}.to_json
      end

      it "succeeds" do
        post_form("foo")
        expect(response.status_code).to eq(302)
      end

      it "succeeds" do
        post_json("foo")
        expect(response.status_code).to eq(200)
      end

      it "redirects to the object" do
        post_form("foo")
        expect(response.headers["Location"]).to eq("/remote/objects/#{visible.id}")
      end

      it "returns the saved labels" do
        post_json("foo\nbar")
        expect(JSON.parse(response.body)["labels"]).to eq("foo\nbar")
      end

      it "saves the labels in the order submitted" do
        post_form("foo\nbar")
        expect(label_names).to eq(["foo", "bar"])
      end

      it "saves the labels in the order submitted" do
        post_json("foo\nbar")
        expect(label_names).to eq(["foo", "bar"])
      end

      it "saves a label with spaces as one label" do
        post_form("to read")
        expect(label_names).to eq(["to read"])
      end

      it "saves a label with spaces as one label" do
        post_json("to read")
        expect(label_names).to eq(["to read"])
      end

      it "ignores a leading § and surrounding whitespace" do
        post_form("  § foo  ")
        expect(label_names).to eq(["foo"])
      end

      it "ignores a leading § and surrounding whitespace" do
        post_json("  § foo  ")
        expect(label_names).to eq(["foo"])
      end

      it "ignores blank lines" do
        post_form("foo\n\n  \nbar")
        expect(label_names).to eq(["foo", "bar"])
      end

      it "ignores blank lines" do
        post_json("foo\n\n  \nbar")
        expect(label_names).to eq(["foo", "bar"])
      end

      it "ignores a label that differs only in case" do
        post_form("foo\nFOO\nbar")
        expect(label_names).to eq(["foo", "bar"])
      end

      it "ignores a label that differs only in case" do
        post_json("foo\nFOO\nbar")
        expect(label_names).to eq(["foo", "bar"])
      end

      context "given labels" do
        let_create!(:label, named: :one, owner: actor, subject: visible, name: "foo")
        let_create!(:label, named: :two, owner: actor, subject: visible, name: "bar")

        it "replaces them with the labels submitted" do
          post_form("qux\nfoo")
          expect(label_names).to eq(["qux", "foo"])
        end

        it "replaces them with the labels submitted" do
          post_json("qux\nfoo")
          expect(label_names).to eq(["qux", "foo"])
        end

        it "removes them if no labels are submitted" do
          post_form("")
          expect(label_names).to be_empty
        end

        it "removes them if no labels are submitted" do
          post_json("")
          expect(label_names).to be_empty
        end

        it "does not remove them if the labels are missing" do
          post "/remote/objects/#{visible.id}/labels", FORM_DATA, "other=foo"
          expect(label_names).to eq(["foo", "bar"])
        end

        it "does not remove them if the labels are missing" do
          post "/remote/objects/#{visible.id}/labels", JSON_DATA, %({"other":"foo"})
          expect(label_names).to eq(["foo", "bar"])
        end

        context "and a label owned by another actor" do
          let_create(:actor, named: :other)
          let_create!(:label, named: :three, owner: other, subject: visible, name: "baz")

          it "does not remove that label" do
            post_form("")
            expect(Tag::Label.where(owner: other, subject: visible).map(&.name)).to eq(["baz"])
          end

          it "does not remove that label" do
            post_json("")
            expect(Tag::Label.where(owner: other, subject: visible).map(&.name)).to eq(["baz"])
          end
        end

        context "and a label on another object" do
          let_create!(:label, named: :three, owner: actor, subject: remote, name: "baz")

          it "does not remove that label" do
            post_form("")
            expect(Tag::Label.where(owner: actor, subject: remote).map(&.name)).to eq(["baz"])
          end

          it "does not remove that label" do
            post_json("")
            expect(Tag::Label.where(owner: actor, subject: remote).map(&.name)).to eq(["baz"])
          end
        end
      end

      it "returns 400 if the labels are missing" do
        post "/remote/objects/#{visible.id}/labels", FORM_DATA, "other=foo"
        expect(response.status_code).to eq(400)
      end

      it "returns 400 if the labels are missing" do
        post "/remote/objects/#{visible.id}/labels", JSON_DATA, %({"other":"foo"})
        expect(response.status_code).to eq(400)
      end

      it "returns 400 if the labels are not a string" do
        [%(["foo","bar"]), %({"foo":"bar"}), "1", "true", "null"].each do |value|
          post "/remote/objects/#{visible.id}/labels", JSON_DATA, %({"labels":#{value}})
          expect(response.status_code).to eq(400), "expected #{value} to be rejected"
        end
      end

      it "returns 400 if the labels are not valid UTF-8" do
        post "/remote/objects/#{visible.id}/labels", FORM_DATA, "labels=%FF"
        expect(response.status_code).to eq(400)
      end

      it "returns 400 if the labels are not valid UTF-8" do
        post "/remote/objects/#{visible.id}/labels", JSON_DATA, %({"labels":"\xFF"})
        expect(response.status_code).to eq(400)
      end

      it "returns 400 if the JSON is invalid" do
        post "/remote/objects/#{visible.id}/labels", JSON_DATA, %({"labels":)
        expect(response.status_code).to eq(400)
      end

      it "returns 404 if the user can't view the object" do
        post "/remote/objects/#{notvisible.id}/labels", FORM_DATA, "labels=foo"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if the user can't view the object" do
        post "/remote/objects/#{notvisible.id}/labels", JSON_DATA, %({"labels":"foo"})
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is draft" do
        post "/remote/objects/#{draft.id}/labels", FORM_DATA, "labels=foo"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is draft" do
        post "/remote/objects/#{draft.id}/labels", JSON_DATA, %({"labels":"foo"})
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        post "/remote/objects/999999/labels", FORM_DATA, "labels=foo"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        post "/remote/objects/999999/labels", JSON_DATA, %({"labels":"foo"})
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "POST /remote/objects/:id/bookmark" do
    it "returns 401" do
      post "/remote/objects/0/bookmark"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        post "/remote/objects/#{visible.id}/bookmark"
        expect(response.status_code).to eq(302)
      end

      it "creates bookmark relationship" do
        post "/remote/objects/#{visible.id}/bookmark"
        expect(Relationship::Content::Bookmark.find?(actor: actor, object: visible)).not_to be_nil
      end

      context "given a bookmark" do
        let_create!(:bookmark_relationship, actor: actor, object: visible)

        it "is idempotent" do
          expect { post "/remote/objects/#{visible.id}/bookmark" }
            .not_to change { Relationship::Content::Bookmark.count(actor: actor, object: visible) }
        end
      end

      it "returns 404 if object is draft" do
        post "/remote/objects/#{draft.id}/bookmark"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        post "/remote/objects/999999/bookmark"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "DELETE /objects/:id/bookmark" do
    it "returns 401" do
      delete "/remote/objects/0/bookmark"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      context "given a bookmark" do
        let_create!(:bookmark_relationship, actor: actor, object: visible)

        it "succeeds" do
          delete "/remote/objects/#{visible.id}/bookmark"
          expect(response.status_code).to eq(302)
        end

        it "removes bookmark relationship" do
          delete "/remote/objects/#{visible.id}/bookmark"
          expect(Relationship::Content::Bookmark.find?(actor: actor, object: visible)).to be_nil
        end
      end

      it "is idempotent" do
        expect { delete "/remote/objects/#{visible.id}/bookmark" }
          .not_to change { Relationship::Content::Bookmark.count(actor: actor, object: visible) }
      end

      it "returns 404 if object is draft" do
        delete "/remote/objects/#{draft.id}/bookmark"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        delete "/remote/objects/999999/bookmark"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "POST /remote/objects/:id/pin" do
    it "returns 401" do
      post "/remote/objects/0/pin"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        post "/remote/objects/#{reply.id}/pin"
        expect(response.status_code).to eq(302)
      end

      it "creates pin relationship" do
        post "/remote/objects/#{reply.id}/pin"
        expect(Relationship::Content::Pin.find?(actor: actor, object: reply)).not_to be_nil
      end

      context "given a pin" do
        let_create!(:pin_relationship, actor: actor, object: reply)

        it "is idempotent" do
          expect { post "/remote/objects/#{reply.id}/pin" }
            .not_to change { Relationship::Content::Pin.count(actor: actor, object: reply) }
        end
      end

      it "returns 403 if object is not attributed to actor" do
        post "/remote/objects/#{visible.id}/pin"
        expect(response.status_code).to eq(403)
      end

      it "returns 404 if object is draft" do
        post "/remote/objects/#{draft.id}/pin"
        expect(response.status_code).to eq(404)
      end

      it "returns 403 if object is not visible" do
        reply.assign(visible: false).save
        post "/remote/objects/#{reply.id}/pin"
        expect(response.status_code).to eq(403)
      end

      it "does not create a pin relationship if object is not visible" do
        reply.assign(visible: false).save
        expect { post "/remote/objects/#{reply.id}/pin" }
          .not_to change { Relationship::Content::Pin.count(actor: actor, object: reply) }
      end

      it "returns 404 if object does not exist" do
        post "/remote/objects/999999/pin"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "DELETE /remote/objects/:id/pin" do
    it "returns 401" do
      delete "/remote/objects/0/pin"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      context "given a pin" do
        let_create!(:pin_relationship, actor: actor, object: reply)

        it "succeeds" do
          delete "/remote/objects/#{reply.id}/pin"
          expect(response.status_code).to eq(302)
        end

        it "removes pin relationship" do
          delete "/remote/objects/#{reply.id}/pin"
          expect(Relationship::Content::Pin.find?(actor: actor, object: reply)).to be_nil
        end
      end

      it "is idempotent" do
        expect { delete "/remote/objects/#{reply.id}/pin" }
          .not_to change { Relationship::Content::Pin.count(actor: actor, object: reply) }
      end

      it "returns 403 if object is not attributed to actor" do
        delete "/remote/objects/#{visible.id}/pin"
        expect(response.status_code).to eq(403)
      end

      it "returns 404 if object is draft" do
        delete "/remote/objects/#{draft.id}/pin"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        delete "/remote/objects/999999/pin"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "POST /remote/objects/:id/fetch/start" do
    it "returns 401" do
      post "/remote/objects/0/fetch/start"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        post "/remote/objects/#{visible.id}/fetch/start"
        expect(response.status_code).to eq(302)
      end

      it "does not follow the thread" do
        post "/remote/objects/#{visible.id}/fetch/start"
        expect(Relationship::Content::Follow::Thread.all.map(&.thread)).to be_empty
      end

      it "begins fetching the thread" do
        post "/remote/objects/#{visible.id}/fetch/start"
        expect(Task::Fetch::Thread.all.map(&.thread)).to contain_exactly(visible.iri)
      end

      context "within a turbo-frame" do
        it "succeeds" do
          post "/remote/objects/#{visible.id}/fetch/start", TURBO_FRAME
          expect(response.status_code).to eq(200)
        end
      end

      context "given a reply" do
        let_create!(:object, named: :reply, in_reply_to: visible)

        before_each { put_in_inbox(owner: actor, object: reply) }

        it "succeeds" do
          post "/remote/objects/#{reply.id}/fetch/start"
          expect(response.status_code).to eq(302)
        end

        it "does not follow the thread" do
          post "/remote/objects/#{reply.id}/fetch/start"
          expect(Relationship::Content::Follow::Thread.all.map(&.thread)).to be_empty
        end

        it "begins fetching the thread" do
          post "/remote/objects/#{reply.id}/fetch/start"
          expect(Task::Fetch::Thread.all.map(&.thread)).to contain_exactly(visible.iri)
        end
      end

      context "given an existing follow and fetch" do
        let_create!(:follow_thread_relationship, actor: actor, thread: visible.thread)
        let_create!(:fetch_thread_task, source: actor, thread: visible.thread)

        it "succeeds" do
          post "/remote/objects/#{visible.id}/fetch/start"
          expect(response.status_code).to eq(302)
        end

        it "does not change the count of follow relationships" do
          expect { post "/remote/objects/#{visible.id}/fetch/start" }
            .not_to change { Relationship::Content::Follow::Thread.count(thread: visible.iri) }
        end

        it "does not change the count of fetch tasks" do
          expect { post "/remote/objects/#{visible.id}/fetch/start" }
            .not_to change { Task::Fetch::Thread.count(thread: visible.iri) }
        end

        context "where the fetch is complete but has failed" do
          before_each { fetch_thread_task.assign(complete: true, backtrace: ["error"]).save }

          it "clears the backtrace" do
            expect { post "/remote/objects/#{visible.id}/fetch/start" }.to change { fetch_thread_task.reload!.backtrace }.to(nil)
          end
        end
      end

      it "returns 404 if object is draft" do
        post "/remote/objects/#{draft.id}/fetch/start"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object is special" do
        post "/remote/objects/#{special.id}/fetch/start"
        expect(response.status_code).to eq(404)
      end

      it "returns 404 if object does not exist" do
        post "/remote/objects/999999/fetch/start"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "POST /remote/objects/:id/fetch/cancel" do
    it "returns 401" do
      post "/remote/objects/0/fetch/cancel"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "succeeds" do
        post "/remote/objects/#{visible.id}/fetch/cancel"
        expect(response.status_code).to eq(302)
      end

      context "within a turbo-frame" do
        it "succeeds" do
          post "/remote/objects/#{visible.id}/fetch/cancel", TURBO_FRAME
          expect(response.status_code).to eq(200)
        end
      end

      context "given a follow and fetch" do
        let_create(:object, named: :reply, in_reply_to: visible)
        let_create!(:follow_thread_relationship, actor: actor, thread: reply.thread)
        let_create!(:fetch_thread_task, source: actor, thread: reply.thread)

        it "succeeds" do
          post "/remote/objects/#{visible.id}/fetch/cancel"
          expect(response.status_code).to eq(302)
        end

        it "does not unfollow the thread" do
          post "/remote/objects/#{visible.id}/fetch/cancel"
          expect(Relationship::Content::Follow::Thread.all.map(&.thread)).to contain_exactly(reply.thread)
        end

        it "stops fetching the thread" do
          post "/remote/objects/#{visible.id}/fetch/cancel"
          expect(Task::Fetch::Thread.where(complete: true).map(&.thread)).to contain_exactly(reply.thread)
        end

        context "within a turbo-frame" do
          it "succeeds" do
            post "/remote/objects/#{visible.id}/fetch/cancel", TURBO_FRAME
            expect(response.status_code).to eq(200)
          end
        end

        context "given a reply" do
          let_create!(:object, named: :reply, in_reply_to: visible)

          before_each { put_in_inbox(owner: actor, object: reply) }

          it "succeeds" do
            post "/remote/objects/#{reply.id}/fetch/cancel"
            expect(response.status_code).to eq(302)
          end

          it "does not unfollow the root object of the thread" do
            post "/remote/objects/#{reply.id}/fetch/cancel"
            expect(Relationship::Content::Follow::Thread.all.map(&.thread)).to contain_exactly(visible.thread)
          end

          it "stops fetching the root object of the thread" do
            post "/remote/objects/#{reply.id}/fetch/cancel"
            expect(Task::Fetch::Thread.where(complete: true).map(&.thread)).to contain_exactly(visible.iri)
          end

          context "within a turbo-frame" do
            it "succeeds" do
              post "/remote/objects/#{reply.id}/fetch/cancel", TURBO_FRAME
              expect(response.status_code).to eq(200)
            end
          end
        end

        it "returns 404 if object is draft" do
          post "/remote/objects/#{draft.id}/fetch/cancel"
          expect(response.status_code).to eq(404)
        end

        it "returns 404 if object is special" do
          post "/remote/objects/#{special.id}/fetch/cancel"
          expect(response.status_code).to eq(404)
        end

        it "returns 404 if object does not exist" do
          post "/remote/objects/999999/fetch/cancel"
          expect(response.status_code).to eq(404)
        end
      end
    end
  end

  def_mock Ktistec::Translator

  describe "POST /remote/objects/:id/translation/create" do
    it "returns 401" do
      post "/remote/objects/0/translation/create"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      before_each { put_in_inbox(owner: actor, object: remote) }

      it "succeeds" do
        post "/remote/objects/#{remote.id}/translation/create"
        expect(response.status_code).to eq(302)
      end

      it "does not create a translation" do
        expect { post "/remote/objects/#{remote.id}/translation/create" }
          .not_to change { remote.reload!.translations.size }
      end

      context "given a translator" do
        let(translator) do
          mock(Ktistec::Translator).tap do |translator|
            allow(translator).to receive(:translate).and_return({name: "name", summary: "zusammenfassung", content: "inhalt"})
          end
        end

        before_each { ::Ktistec.set_translator(translator) }
        after_each { ::Ktistec.clear_translator }

        it "does not create a translation" do
          expect { post "/remote/objects/#{remote.id}/translation/create" }
            .not_to change { remote.reload!.translations.size }
        end

        context "and an account and an object with the same primary language" do
          before_each do
            Global.account.not_nil!.assign(language: "en-US").save
            remote.assign(language: "en-GB").save
          end

          it "does not create a translation" do
            expect { post "/remote/objects/#{remote.id}/translation/create" }
              .not_to change { remote.reload!.translations.size }
          end
        end

        context "and an account and an object with different languages" do
          before_each do
            Global.account.not_nil!.assign(language: "de").save
            remote.assign(language: "en").save
          end

          it "creates a translation" do
            expect { post "/remote/objects/#{remote.id}/translation/create" }
              .to change { remote.reload!.translations.size }.by(1)
          end
        end
      end

      it "returns 404 if object does not exist" do
        post "/remote/objects/999999/translation/create"
        expect(response.status_code).to eq(404)
      end
    end
  end

  describe "POST /remote/objects/:id/translation/clear" do
    let_create!(:translation, origin: remote)

    it "returns 401" do
      post "/remote/objects/0/translation/clear"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      before_each { put_in_inbox(owner: actor, object: remote) }

      it "succeeds" do
        post "/remote/objects/#{remote.id}/translation/clear"
        expect(response.status_code).to eq(302)
      end

      it "destroys the translation" do
        expect { post "/remote/objects/#{remote.id}/translation/clear" }
          .to change { remote.reload!.translations.size }.by(-1)
      end

      it "returns 404 if object does not exist" do
        post "/remote/objects/999999/translation/clear"
        expect(response.status_code).to eq(404)
      end
    end
  end
end
