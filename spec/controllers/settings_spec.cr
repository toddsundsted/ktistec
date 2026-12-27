require "../../src/controllers/settings"
require "../../src/services/feed/backend/criteria"

require "../spec_helper/controller"
require "../spec_helper/factory"
require "../spec_helper/feed/queue"

Spectator.describe SettingsController do
  setup_spec

  let(actor) { register.actor }

  describe "GET /settings" do
    it "returns 401 if not authorized" do
      get "/settings"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      context "and accepting HTML" do
        let(headers) { HTTP::Headers{"Accept" => "text/html"} }

        it "succeeds" do
          get "/settings", headers
          expect(response.status_code).to eq(200)
        end

        it "renders a form for name, summary, image, and icon" do
          get "/settings", headers
          expect(XML.parse_html(response.body).xpath_nodes("//form[.//input[@name='name']][.//input[@name='summary']][.//input[@name='image']][.//input[@name='icon']]")).not_to be_empty
        end

        it "renders a form for site, image, description, footer" do
          get "/settings", headers
          expect(XML.parse_html(response.body).xpath_nodes("//form[.//input[@name='site']][.//input[@name='image']][.//textarea[@name='description']][.//input[@name='footer']]")).not_to be_empty
        end

        it "renders radio buttons for default_editor" do
          get "/settings", headers
          expect(XML.parse_html(response.body).xpath_nodes("//form//input[@name='default_editor'][@type='radio']")).not_to be_empty
        end

        let(timeline_feed_options) { XML.parse_html(response.body).xpath_nodes("//form//select[@name='timeline_feed']/option") }
        let(timeline_feed_selected) { XML.parse_html(response.body).xpath_nodes("//form//select[@name='timeline_feed']/option[@selected]") }
        let(timeline_feed_labels) { XML.parse_html(response.body).xpath_nodes("//form//select[@name='timeline_feed']/following-sibling::*[contains(concat(' ',@class,' '),' label ')]") }

        it "offers only the timeline" do
          get "/settings", headers
          expect(timeline_feed_options.map(&.["value"])).to eq([""])
        end

        context "given a published feed" do
          let_create!(:feed, owner: actor, name: "Feed", draft: false)

          it "offers the timeline and the feed" do
            get "/settings", headers
            expect(timeline_feed_options.map(&.["value"])).to eq(["", feed.slug])
          end

          it "selects the timeline" do
            get "/settings", headers
            expect(timeline_feed_selected.map(&.["value"])).to eq([""])
          end

          context "that is the timeline feed" do
            before_each { Global.account.not_nil!.assign(timeline_feed: feed.slug).save }

            it "selects the feed" do
              get "/settings", headers
              expect(timeline_feed_selected.map(&.["value"])).to eq([feed.slug])
            end

            it "succeeds" do
              get "/settings", headers
              expect(response.status_code).to eq(200)
            end

            it "does not warn about the feed" do
              get "/settings", headers
              expect(timeline_feed_labels).to be_empty
            end

            context "and has been deleted" do
              before_each { feed.destroy }

              it "keeps the feed selected but marked as deleted" do
                get "/settings", headers
                expect(timeline_feed_selected.map(&.text)).to eq(["#{feed.slug} (deleted)"])
              end

              it "warns that the feed has been deleted" do
                get "/settings", headers
                expect(timeline_feed_labels.map(&.text)).to have(/has been deleted/)
              end
            end

            context "and its judge is paused" do
              pause_judge(feed.backend, until: 1.hour.from_now)

              it "keeps the feed selected but marked as paused" do
                get "/settings", headers
                expect(timeline_feed_selected.map(&.text)).to eq([feed.name])
              end

              it "warns that the feed's judge is paused" do
                get "/settings", headers
                expect(timeline_feed_labels.map(&.text)).to have(/is paused/)
              end
            end
          end
        end

        context "given a draft feed" do
          let_create!(:feed, owner: actor, name: "Feed", draft: true)

          it "offers only the timeline" do
            get "/settings", headers
            expect(timeline_feed_options.map(&.["value"])).to eq([""])
          end
        end

        before_each do
          ENV.delete("DEEPL_API_KEY")
          ENV.delete("LIBRETRANSLATE_API_KEY")
        end
        after_each do
          ENV.delete("DEEPL_API_KEY")
          ENV.delete("LIBRETRANSLATE_API_KEY")
        end

        it "does not render an option for the translator service" do
          get "/settings", headers
          expect(XML.parse_html(response.body).xpath_nodes("//form[.//input[@name='translator_service']]//input[@type='radio']")).to be_empty
        end

        it "does not render an input for the service URL" do
          get "/settings", headers
          expect(XML.parse_html(response.body).xpath_nodes("//form[.//input[@name='translator_url']]//input[@type='text']")).to be_empty
        end

        context "given an API key for the DeepL service" do
          before_each { ENV["DEEPL_API_KEY"] = "API_KEY" }
          after_each { ENV.delete("DEEPL_API_KEY") }

          it "renders an option for the DeepL service" do
            get "/settings", headers
            expect(XML.parse_html(response.body).xpath_nodes("//form[.//input[@name='translator_service']]//input[@type='radio']/@value")).to have("deepl")
          end

          it "does not render an option for the LibreTranslate service" do
            get "/settings", headers
            expect(XML.parse_html(response.body).xpath_nodes("//form[.//input[@name='translator_service']]//input[@type='radio']/@value")).not_to have("libretranslate")
          end

          it "renders an input for the service URL" do
            get "/settings", headers
            expect(XML.parse_html(response.body).xpath_nodes("//form[.//input[@name='translator_url']]//input[@type='text']")).not_to be_empty
          end
        end

        context "given an API key for the LibreTranslate service" do
          before_each { ENV["LIBRETRANSLATE_API_KEY"] = "API_KEY" }
          after_each { ENV.delete("LIBRETRANSLATE_API_KEY") }

          it "renders an option for the LibreTranslate service" do
            get "/settings", headers
            expect(XML.parse_html(response.body).xpath_nodes("//form[.//input[@name='translator_service']]//input[@type='radio']/@value")).to have("libretranslate")
          end

          it "does not render an option for the DeepL service" do
            get "/settings", headers
            expect(XML.parse_html(response.body).xpath_nodes("//form[.//input[@name='translator_service']]//input[@type='radio']/@value")).not_to have("deepl")
          end

          it "renders an input for the service URL" do
            get "/settings", headers
            expect(XML.parse_html(response.body).xpath_nodes("//form[.//input[@name='translator_url']]//input[@type='text']")).not_to be_empty
          end
        end
      end

      context "and accepting JSON" do
        let(headers) { HTTP::Headers{"Accept" => "application/json"} }

        it "succeeds" do
          get "/settings", headers
          expect(response.status_code).to eq(200)
        end

        it "renders an object with name, summary, image, and icon" do
          get "/settings", headers
          expect(JSON.parse(response.body).dig("actor").as_h.keys).to have("name", "summary", "image", "icon")
        end

        it "renders an object with site, image, description, and footer" do
          get "/settings", headers
          expect(JSON.parse(response.body).dig("site").as_h.keys).to have("site", "image", "description", "footer")
        end

        it "renders the timeline feed as null" do
          get "/settings", headers
          expect(JSON.parse(response.body).dig("actor").as_h["timeline_feed"]).to eq(JSON::Any.new(nil))
        end

        context "given a timeline feed" do
          let_create!(:feed, owner: actor, name: "Feed", draft: false)

          before_each { Global.account.not_nil!.assign(timeline_feed: feed.slug).save }

          it "renders the feed's slug as the timeline feed" do
            get "/settings", headers
            expect(JSON.parse(response.body).dig("actor", "timeline_feed")).to eq(feed.slug)
          end
        end
      end
    end

    context "with a bearer token" do
      let(account) { register }
      let_create(:oauth2_provider_client, named: :client)
      let_create(:oauth2_provider_access_token, named: :access_token, client: client, account: account)

      it "is rejected" do
        get "/settings", HTTP::Headers{"Authorization" => "Bearer #{access_token.token}", "Accept" => "text/html"}
        expect(response.status_code).to eq(401)
      end

      it "is rejected" do
        get "/settings", HTTP::Headers{"Authorization" => "Bearer #{access_token.token}", "Accept" => "application/json"}
        expect(response.status_code).to eq(401)
      end
    end
  end

  describe "POST /settings/actor" do
    it "returns 401 if not authorized" do
      post "/settings/actor"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      let(account) { Global.account.not_nil! }

      context "when changing the password" do
        let(headers) { HTTP::Headers{"Content-Type" => "application/x-www-form-urlencoded"} }

        before_each do
          Session.new(account).save
          Session.new(account).save
        end

        pre_condition { expect(account.sessions.size).to eq(3) }

        it "invalidates existing sessions" do
          expect { post "/settings/actor", headers, "password=foobarbaz1%21" }
            .to change { account.reload!.sessions.size }.from(3).to(0)
        end

        context "given an OAuth access token" do
          let_create!(:oauth2_provider_client, named: oauth_client)
          let_create!(:oauth2_provider_access_token, named: nil, client: oauth_client, account: account)

          it "invalidates the access token" do
            expect { post "/settings/actor", headers, "password=foobarbaz1%21" }
              .to change { OAuth2::Provider::AccessToken.count(account: account) }.from(1).to(0)
          end
        end

        it "redirects to the sign-in page" do
          post "/settings/actor", headers, "password=foobarbaz1%21"
          expect(response.status_code).to eq(302)
          expect(response.headers.to_a).to have({"Location", ["/sessions"]})
        end

        it "does not federate an Update of the actor" do
          expect { post "/settings/actor", headers, "password=foobarbaz1%21" }
            .not_to change { ActivityPub::Activity::Update.count }
        end
      end

      context "and posting urlencoded data" do
        let(headers) { HTTP::Headers{"Content-Type" => "application/x-www-form-urlencoded"} }

        let(query_string) do
          [
            "name=Foo+Bar",
            "summary=Blah+Blah",
            "password=foobarbaz1%21",
            "language=fr",
            "timezone=Etc%2FGMT",
            "image=%2Ffoo%2Fbar%2Fbaz",
            "icon=%2Ffoo%2Fbar%2Fbaz",
          ].join("&")
        end

        it "succeeds" do
          post "/settings/actor", headers, query_string
          expect(response.status_code).to eq(302)
        end

        it "federates an Update of the actor" do
          expect { post "/settings/actor", headers, "name=Foo+Bar" }
            .to change { ActivityPub::Activity::Update.count }.by(1)
        end

        it "updates the name" do
          post "/settings/actor", headers, "name=Foo+Bar"
          expect(actor.reload!.name).to eq("Foo Bar")
        end

        context "given an actor with a name" do
          before_each { actor.assign(name: "Foo Bar").save }

          it "updates the name if blank" do
            expect { post "/settings/actor", headers, "name=" }
              .to change { actor.reload!.name }.from("Foo Bar").to("")
          end
        end

        it "updates the summary" do
          post "/settings/actor", headers, "summary=Blah+Blah"
          expect(actor.reload!.summary).to eq("Blah Blah")
        end

        it "updates the language" do
          post "/settings/actor", headers, "language=fr"
          expect(account.reload!.language).to eq("fr")
        end

        context "given an account with a language" do
          before_each { account.assign(language: "en").save }

          it "does not update the language if blank" do
            expect { post "/settings/actor", headers, "language=" }
              .not_to change { account.reload!.language }
          end
        end

        it "updates the timezone" do
          post "/settings/actor", headers, "timezone=Etc%2FGMT"
          expect(account.reload!.timezone).to eq("Etc/GMT")
        end

        context "given an account with a timezone" do
          before_each { account.assign(timezone: "America/New_York").save }

          it "does not update the timezone if blank" do
            expect { post "/settings/actor", headers, "timezone=" }
              .not_to change { account.reload!.timezone }
          end
        end

        it "updates the default_editor to markdown" do
          post "/settings/actor", headers, "default_editor=text%2Fmarkdown"
          expect(account.reload!.default_editor).to eq("text/markdown")
        end

        it "updates the default_editor to rich text" do
          post "/settings/actor", headers, "default_editor=text%2Fhtml%3B+editor%3Dtrix"
          expect(account.reload!.default_editor).to eq("text/html; editor=trix")
        end

        context "given an account with markdown as default editor" do
          before_each { account.assign(default_editor: "text/markdown").save }

          it "does not update the default_editor if not provided" do
            expect { post "/settings/actor", headers, "name=Test" }
              .not_to change { account.reload!.default_editor }
          end
        end

        it "rejects an unknown timeline feed" do
          post "/settings/actor", headers, "timeline_feed=unknown"
          expect(response.status_code).to eq(422)
        end

        context "given a published feed" do
          let_create!(:feed, owner: actor, name: "Feed", draft: false)

          it "sets it as the timeline feed" do
            post "/settings/actor", headers, "timeline_feed=#{feed.slug}"
            expect(account.reload!.timeline_feed).to eq(feed.slug)
          end

          context "that is the timeline feed" do
            before_each { account.assign(timeline_feed: feed.slug).save }

            it "selects the timeline if blank" do
              post "/settings/actor", headers, "timeline_feed="
              expect(account.reload!.timeline_feed).to be_nil
            end

            it "leaves the timeline feed unchanged if not provided" do
              expect { post "/settings/actor", headers, "name=Test" }
                .not_to change { account.reload!.timeline_feed }
            end
          end
        end

        it "updates the password" do
          expect { post "/settings/actor", headers, "password=foobarbaz1%21" }
            .to change { account.reload!.encrypted_password }
        end

        it "does not update the password if blank" do
          expect { post "/settings/actor", headers, "password=" }
            .not_to change { account.reload!.encrypted_password }
        end

        it "does not update the password if empty" do
          expect { post "/settings/actor", headers, "password=%20" }
            .not_to change { account.reload!.encrypted_password }
        end

        it "updates the image" do
          post "/settings/actor", headers, "image=%2Ffoo%2Fbar%2Fbaz"
          expect(actor.reload!.image).to eq("https://test.test/foo/bar/baz")
        end

        it "updates the icon" do
          post "/settings/actor", headers, "icon=%2Ffoo%2Fbar%2Fbaz"
          expect(actor.reload!.icon).to eq("https://test.test/foo/bar/baz")
        end

        context "given an actor with an image and an icon" do
          before_each { actor.assign(image: "https://test.test/foo/bar/baz", icon: "https://test.test/foo/bar/baz").save }

          it "removes the image" do
            post "/settings/actor", headers, "image="
            expect(actor.reload!.image).to be_nil
          end

          it "removes the icon" do
            post "/settings/actor", headers, "icon="
            expect(actor.reload!.icon).to be_nil
          end
        end

        it "updates manually_approve_quotes to false when unchecked" do
          account.assign(manually_approve_quotes: true).save
          expect { post "/settings/actor", headers, "" }
            .to change { account.reload!.manually_approve_quotes }.from(true).to(false)
        end

        it "updates manually_approve_quotes to true when checked" do
          account.assign(manually_approve_quotes: false).save
          expect { post "/settings/actor", headers, "manually_approve_quotes=1" }
            .to change { account.reload!.manually_approve_quotes }.from(false).to(true)
        end

        it "updates the attachments" do
          post "/settings/actor", headers, "attachment_0_name=Blog&attachment_0_value=https://beowulf.example.com"
          attachments = actor.reload!.attachments.not_nil!
          expect(attachments.size).to eq(1)
          expect(attachments.first.name).to eq("Blog")
          expect(attachments.first.value).to eq("https://beowulf.example.com")
        end

        it "updates the pinned_collections" do
          post "/settings/actor", headers, "pinned_0_label=Likes&pinned_0_path=%2Factors%2F#{actor.username}%2Flikes&pinned_1_label=Crystal&pinned_1_path=%2Ftags%2Fcrystallang"
          pinned = account.reload!.pinned_collections
          expect(pinned.size).to eq(2)
          expect(pinned["Likes"]).to eq("/actors/#{actor.username}/likes")
          expect(pinned["Crystal"]).to eq("/tags/crystallang")
        end

        context "given an account with pinned collections" do
          before_each { account.assign(pinned_collections: {"Bookmarks" => "/actors/#{actor.username}/bookmarks"}).save }

          it "clears the pinned_collections" do
            expect { post "/settings/actor", headers, "" }
              .to change { account.reload!.pinned_collections.size }.from(1).to(0)
          end
        end

        it "returns 422 when validation fails" do
          post "/settings/actor", headers, "pinned_0_label=Invalid&pinned_0_path=%2Finvalid%2Fpath"
          expect(response.status_code).to eq(422)
        end
      end

      context "and posting form data" do
        let(form) do
          String.build do |io|
            HTTP::FormData.build(io) do |form_data|
              metadata = HTTP::FormData::FileMetadata.new(filename: "image.jpg")
              form_data.file("image", IO::Memory.new("0123456789"), metadata)
              metadata = HTTP::FormData::FileMetadata.new(filename: "icon.jpg")
              form_data.file("icon", IO::Memory.new("0123456789"), metadata)
            end
          end
        end

        let(headers) do
          HTTP::Headers{"Content-Type" => %Q{multipart/form-data; boundary="#{form.lines.first[2..-1]}"}}
        end

        macro uploaded_image(actor)
          "#{Dir.tempdir}#{URI.parse({{actor}}.reload!.image.not_nil!).path}"
        end

        it "updates the image" do
          expect { post "/settings/actor", headers, form }.to change { actor.reload!.image }.from(nil)
        end

        it "updates the icon" do
          expect { post "/settings/actor", headers, form }.to change { actor.reload!.icon }.from(nil)
        end

        it "stores the image file" do
          post "/settings/actor", headers, form
          expect(File.exists?(uploaded_image(actor))).to be(true)
        end

        it "makes the image file readable" do
          post "/settings/actor", headers, form
          expect(File.info(uploaded_image(actor)).permissions).to contain(File::Permissions[OtherRead, GroupRead, OwnerRead])
        end

        it "stores the icon file" do
          post "/settings/actor", headers, form
          expect(File.exists?(uploaded_image(actor))).to be(true)
        end

        it "makes the icon file readable" do
          post "/settings/actor", headers, form
          expect(File.info(uploaded_image(actor)).permissions).to contain(File::Permissions[OtherRead, GroupRead, OwnerRead])
        end

        context "given existing image and icon" do
          before_each do
            actor.assign(image: "https://test.test/foo/bar.jpg", icon: "https://test.test/foo/bar.jpg").save
          end

          it "updates the image" do
            expect { post "/settings/actor", headers, form }.to change { actor.reload!.image }.from("https://test.test/foo/bar.jpg")
          end

          it "updates the icon" do
            expect { post "/settings/actor", headers, form }.to change { actor.reload!.icon }.from("https://test.test/foo/bar.jpg")
          end
        end
      end

      context "and posting JSON data" do
        let(headers) { HTTP::Headers{"Content-Type" => "application/json"} }

        let(json_string) do
          {
            name:     "Foo Bar",
            summary:  "Blah Blah",
            password: "foobarbaz1!",
            language: "fr",
            timezone: "Etc/GMT",
            image:    "/foo/bar/baz",
            icon:     "/foo/bar/baz",
          }.to_json
        end

        it "succeeds" do
          post "/settings/actor", headers, json_string
          expect(response.status_code).to eq(302)
        end

        it "updates the name" do
          post "/settings/actor", headers, %q|{"name":"Foo Bar"}|
          expect(actor.reload!.name).to eq("Foo Bar")
        end

        context "given an actor with a name" do
          before_each { actor.assign(name: "Foo Bar").save }

          it "updates the name if blank" do
            expect { post "/settings/actor", headers, %q|{"name":""}| }
              .to change { actor.reload!.name }.from("Foo Bar").to("")
          end
        end

        it "updates the summary" do
          post "/settings/actor", headers, %q|{"summary":"Blah Blah"}|
          expect(actor.reload!.summary).to eq("Blah Blah")
        end

        it "updates the language" do
          post "/settings/actor", headers, %q|{"language":"fr"}|
          expect(account.reload!.language).to eq("fr")
        end

        context "given an account with a language" do
          before_each { account.assign(language: "en").save }

          it "does not update the language if blank" do
            expect { post "/settings/actor", headers, %q|{"language":""}| }
              .not_to change { account.reload!.language }
          end
        end

        it "updates the timezone" do
          post "/settings/actor", headers, %q|{"name":"","summary":"","timezone":"Etc/GMT"}|
          expect(account.reload!.timezone).to eq("Etc/GMT")
        end

        context "given an account with a timezone" do
          before_each { account.assign(timezone: "America/New_York").save }

          it "does not update the timezone if blank" do
            expect { post "/settings/actor", headers, %q|{"timezone":""}| }
              .not_to change { account.reload!.timezone }
          end
        end

        it "updates the default_editor to markdown" do
          post "/settings/actor", headers, %q|{"default_editor":"text/markdown"}|
          expect(account.reload!.default_editor).to eq("text/markdown")
        end

        it "updates the default_editor to rich text" do
          post "/settings/actor", headers, %q|{"default_editor":"text/html; editor=trix"}|
          expect(account.reload!.default_editor).to eq("text/html; editor=trix")
        end

        context "given an account with markdown as default editor" do
          before_each { account.assign(default_editor: "text/markdown").save }

          it "does not update the default_editor if not provided" do
            expect { post "/settings/actor", headers, %q|{"name":"Test"}| }
              .not_to change { account.reload!.default_editor }
          end
        end

        it "rejects an unknown timeline feed" do
          post "/settings/actor", headers, %q|{"timeline_feed":"unknown"}|
          expect(response.status_code).to eq(422)
        end

        context "given a published feed" do
          let_create!(:feed, owner: actor, name: "Feed", draft: false)

          it "sets it as the timeline feed" do
            post "/settings/actor", headers, %Q|{"timeline_feed":"#{feed.slug}"}|
            expect(account.reload!.timeline_feed).to eq(feed.slug)
          end

          context "that is the timeline feed" do
            before_each { account.assign(timeline_feed: feed.slug).save }

            it "selects the timeline if blank" do
              post "/settings/actor", headers, %q|{"timeline_feed":""}|
              expect(account.reload!.timeline_feed).to be_nil
            end

            it "selects the timeline if null" do
              post "/settings/actor", headers, %q|{"timeline_feed":null}|
              expect(account.reload!.timeline_feed).to be_nil
            end

            it "leaves the timeline feed unchanged if not provided" do
              expect { post "/settings/actor", headers, %q|{"name":"Test"}| }
                .not_to change { account.reload!.timeline_feed }
            end
          end
        end

        it "updates the password" do
          expect { post "/settings/actor", headers, %q|{"password":"foobarbaz1!"}| }
            .to change { account.reload!.encrypted_password }
        end

        it "does not update the password if blank" do
          expect { post "/settings/actor", headers, %q|{"password":""}| }
            .not_to change { account.reload!.encrypted_password }
        end

        it "does not update the password if null" do
          expect { post "/settings/actor", headers, %q|{"password":null}| }
            .not_to change { account.reload!.encrypted_password }
        end

        it "updates the image" do
          post "/settings/actor", headers, %q|{"image":"/foo/bar/baz"}|
          expect(actor.reload!.image).to eq("https://test.test/foo/bar/baz")
        end

        it "updates the icon" do
          post "/settings/actor", headers, %q|{"icon":"/foo/bar/baz"}|
          expect(actor.reload!.icon).to eq("https://test.test/foo/bar/baz")
        end

        context "given an actor with an image and an icon" do
          before_each { actor.assign(image: "https://test.test/foo/bar/baz", icon: "https://test.test/foo/bar/baz").save }

          it "removes the image" do
            post "/settings/actor", headers, %q|{"image":null}|
            expect(actor.reload!.image).to be_nil
          end

          it "removes the icon" do
            post "/settings/actor", headers, %q|{"icon":null}|
            expect(actor.reload!.icon).to be_nil
          end
        end

        it "updates manually_approve_quotes to false" do
          account.assign(manually_approve_quotes: true).save
          expect { post "/settings/actor", headers, %q|{"manually_approve_quotes":false}| }
            .to change { account.reload!.manually_approve_quotes }.from(true).to(false)
        end

        it "updates manually_approve_quotes to true" do
          account.assign(manually_approve_quotes: false).save
          expect { post "/settings/actor", headers, %q|{"manually_approve_quotes":true}| }
            .to change { account.reload!.manually_approve_quotes }.from(false).to(true)
        end

        it "updates the attachments" do
          post "/settings/actor", headers, %q|{"attachment_0_name":"Blog","attachment_0_value":"https://beowulf.example.com"}|
          attachments = actor.reload!.attachments.not_nil!
          expect(attachments.size).to eq(1)
          expect(attachments.first.name).to eq("Blog")
          expect(attachments.first.value).to eq("https://beowulf.example.com")
        end

        it "updates the pinned_collections" do
          post "/settings/actor", headers, %Q|{"pinned_0_label":"Likes","pinned_0_path":"/actors/#{actor.username}/likes","pinned_1_label":"Crystal","pinned_1_path":"/tags/crystallang"}|
          pinned = account.reload!.pinned_collections
          expect(pinned.size).to eq(2)
          expect(pinned["Likes"]).to eq("/actors/#{actor.username}/likes")
          expect(pinned["Crystal"]).to eq("/tags/crystallang")
        end

        context "given an account with pinned collections" do
          before_each { account.assign(pinned_collections: {"Bookmarks" => "/actors/#{actor.username}/bookmarks"}).save }

          it "clears the pinned_collections" do
            expect { post "/settings/actor", headers, %q|{}| }
              .to change { account.reload!.pinned_collections.size }.from(1).to(0)
          end
        end

        it "returns 422 when validation fails" do
          post "/settings/actor", headers, %q|{"pinned_0_label":"Invalid","pinned_0_path":"/invalid/path"}|
          expect(response.status_code).to eq(422)
        end
      end
    end
  end

  describe "POST /settings/service" do
    it "returns 401 if not authorized" do
      post "/settings/service"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      after_each do
        Ktistec.set_default_settings
      end

      context "and posting urlencoded data" do
        let(headers) { HTTP::Headers{"Content-Type" => "application/x-www-form-urlencoded"} }

        let(query_string) { "host=https%3A%2F%2Ffoo.bar%2F&site=Name&footer=Copyright+Blah+Blah" }

        it "succeeds" do
          post "/settings/service", headers, query_string
          expect(response.status_code).to eq(302)
        end

        it "does not change the host" do
          expect { post "/settings/service", headers, "host=https%3A%2F%2Ffoo.bar%2F" }
            .not_to change { Ktistec.settings.host }
        end

        it "changes the site" do
          expect { post "/settings/service", headers, "site=Name" }
            .to change { Ktistec.settings.site }
        end

        it "does not change the site" do
          expect { post "/settings/service", headers, "site=" }
            .not_to change { Ktistec.settings.site }
        end

        it "changes the description" do
          expect { post "/settings/service", headers, "description=<p>Server+description</p>" }
            .to change { Ktistec.settings.description }
        end

        context "given a description" do
          before_each { Ktistec.settings.assign({"description" => "<p>Server description</p>"}).save }

          it "clears the description if blank" do
            expect { post "/settings/service", headers, "description=" }
              .to change { Ktistec.settings.description }.from("<p>Server description</p>").to("")
          end
        end

        it "changes the footer" do
          expect { post "/settings/service", headers, "footer=Copyright+Blah+Blah" }
            .to change { Ktistec.settings.footer }
        end

        context "given a footer" do
          before_each { Ktistec.settings.assign({"footer" => "Copyright Blah Blah"}).save }

          it "clears the footer if blank" do
            expect { post "/settings/service", headers, "footer=" }
              .to change { Ktistec.settings.footer }.from("Copyright Blah Blah").to("")
          end
        end

        it "changes the image" do
          expect { post "/settings/service", headers, "image=%2Ffoo%2Fbar%2Fbaz" }
            .to change { Ktistec.settings.image }.from(nil).to("https://test.test/foo/bar/baz")
        end

        context "given an image" do
          before_each { Ktistec.settings.assign({"image" => "https://test.test/foo/bar/baz"}).save }

          it "removes the image" do
            expect { post "/settings/service", headers, "image=" }
              .to change { Ktistec.settings.image }.from("https://test.test/foo/bar/baz").to(nil)
          end
        end
      end

      context "and posting form data" do
        let(form) do
          String.build do |io|
            HTTP::FormData.build(io) do |form_data|
              metadata = HTTP::FormData::FileMetadata.new(filename: "image.jpg")
              form_data.file("image", IO::Memory.new("0123456789"), metadata)
            end
          end
        end

        let(headers) do
          HTTP::Headers{"Content-Type" => %Q{multipart/form-data; boundary="#{form.lines.first[2..-1]}"}}
        end

        macro uploaded_image(settings)
          "#{Dir.tempdir}#{URI.parse(Ktistec.{{settings}}.image.not_nil!).path}"
        end

        it "updates the image" do
          expect { post "/settings/service", headers, form }.to change { Ktistec.settings.image }.from(nil)
        end

        it "stores the image file" do
          post "/settings/service", headers, form
          expect(File.exists?(uploaded_image(settings))).to be(true)
        end

        it "makes the image file readable" do
          post "/settings/service", headers, form
          expect(File.info(uploaded_image(settings)).permissions).to contain(File::Permissions[OtherRead, GroupRead, OwnerRead])
        end

        context "given existing image" do
          before_each do
            Ktistec.settings.assign({"image" => "https://test.test/foo/bar.jpg"}).save
          end

          it "updates the image" do
            expect { post "/settings/service", headers, form }.to change { Ktistec.settings.image }.from("https://test.test/foo/bar.jpg")
          end
        end
      end

      context "and posting JSON data" do
        let(headers) { HTTP::Headers{"Content-Type" => "application/json"} }

        let(json_string) { {"host" => "https://foo.bar/", "site" => "Name", "footer" => "Copyright Blah Blah"}.to_json }

        it "succeeds" do
          post "/settings/service", headers, json_string
          expect(response.status_code).to eq(302)
        end

        it "does not change the host" do
          expect { post "/settings/service", headers, %q|{"host":"https://foo.bar/"}| }
            .not_to change { Ktistec.settings.host }
        end

        it "changes the site" do
          expect { post "/settings/service", headers, %q|{"site":"Name"}| }
            .to change { Ktistec.settings.site }
        end

        it "does not change the site" do
          expect { post "/settings/service", headers, %q|{"site":""}| }
            .not_to change { Ktistec.settings.site }
        end

        it "changes the description" do
          expect { post "/settings/service", headers, %q|{"description":"<p>Server description</p>"}| }
            .to change { Ktistec.settings.description }
        end

        context "given a description" do
          before_each { Ktistec.settings.assign({"description" => "<p>Server description</p>"}).save }

          it "clears the description if blank" do
            expect { post "/settings/service", headers, %q|{"description":""}| }
              .to change { Ktistec.settings.description }.from("<p>Server description</p>").to("")
          end
        end

        it "changes the footer" do
          expect { post "/settings/service", headers, %q|{"footer":"Copyright Blah Blah"}| }
            .to change { Ktistec.settings.footer }
        end

        context "given a footer" do
          before_each { Ktistec.settings.assign({"footer" => "Copyright Blah Blah"}).save }

          it "changes the footer if blank" do
            expect { post "/settings/service", headers, %q|{"footer":""}| }
              .to change { Ktistec.settings.footer }.from("Copyright Blah Blah").to("")
          end
        end

        it "changes the image" do
          expect { post "/settings/service", headers, %q|{"image":"/foo/bar/baz"}| }
            .to change { Ktistec.settings.image }.from(nil).to("https://test.test/foo/bar/baz")
        end

        context "given an image" do
          before_each { Ktistec.settings.assign({"image" => "https://test.test/foo/bar/baz"}).save }

          it "removes the image" do
            expect { post "/settings/service", headers, %q|{"image":null}| }
              .to change { Ktistec.settings.image }.from("https://test.test/foo/bar/baz").to(nil)
          end
        end
      end
    end
  end

  describe "POST /settings/terminate" do
    it "returns 401 if not authorized" do
      post "/settings/terminate"
      expect(response.status_code).to eq(401)
    end

    context "when authorized" do
      sign_in(as: actor.username)

      it "schedules a terminate task" do
        expect { post "/settings/terminate" }.to change { Task::Terminate.count(subject_iri: actor.iri, source_iri: actor.iri) }.by(1)
      end

      it "destroys the account" do
        expect { post "/settings/terminate" }.to change { Account.count }.by(-1)
      end

      let(account) { Account.find(iri: actor.iri) }

      it "invalidates every session for the account" do
        expect { post "/settings/terminate" }
          .to change { Session.count(account: account) }.to(0)
      end

      context "given an OAuth access token" do
        let_create!(:oauth2_provider_client, named: oauth_client)
        let_create!(:oauth2_provider_access_token, named: oauth_token, client: oauth_client, account: account)

        it "invalidates every OAuth access token for the account" do
          expect { post "/settings/terminate" }
            .to change { OAuth2::Provider::AccessToken.count(account: account) }.to(0)
        end
      end

      it "redirects" do
        post "/settings/terminate"
        expect(response.status_code).to eq(302)
        expect(response.headers.to_a).to have({"Location", ["/"]})
      end
    end
  end
end
