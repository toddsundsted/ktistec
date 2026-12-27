require "../../src/controllers/oauth2"
require "../../src/services/oauth2/client_registration"
require "../../src/models/oauth2/provider/client"
require "../../src/models/oauth2/provider/access_token"
require "../../src/models/account"

require "../spec_helper/controller"
require "../spec_helper/factory"

Spectator.describe OAuth2Controller do
  setup_spec

  JSON_HEADERS = HTTP::Headers{"Content-Type" => "application/json"}
  HTML_HEADERS = HTTP::Headers{"Accept" => "text/html", "Content-Type" => "application/x-www-form-urlencoded"}

  before_each do
    OAuth2::ClientRegistration.provisional_clients.clear
    OAuth2Controller.authorization_codes.clear
  end

  let(caching_headers) { {response.headers["Cache-Control"]?, response.headers["Pragma"]?} }

  describe ".authorization_response_uri" do
    let(redirect_uri) { "https://example.com/callback" }
    let(state) { "xyz" }

    subject { described_class.authorization_response_uri(redirect_uri, code: "abc", state: state).to_s }

    it "adds the parameters" do
      expect(subject).to eq("https://example.com/callback?code=abc&state=xyz")
    end

    context "given a redirect URI with a query" do
      let(redirect_uri) { "https://example.com/callback?tenant=7" }

      it "retains the query" do
        expect(subject).to eq("https://example.com/callback?tenant=7&code=abc&state=xyz")
      end
    end

    context "given a redirect URI with a response parameter in its query" do
      let(redirect_uri) { "https://example.com/callback?code=old" }

      it "replaces the parameter" do
        expect(subject).to eq("https://example.com/callback?code=abc&state=xyz")
      end
    end

    context "given a value with reserved characters" do
      let(state) { "a+b&code=c#d%2B" }

      it "encodes the value" do
        expect(subject).to eq("https://example.com/callback?code=abc&state=a%2Bb%26code%3Dc%23d%252B")
      end
    end
  end

  describe "POST /oauth/register" do
    let(body) do
      {
        "redirect_uris" => "https://client.example.com/callback",
        "client_name"   => "Test Client",
      }
    end

    it "registers a new client" do
      post "/oauth/register", headers: JSON_HEADERS, body: body.to_json

      expect(response.status_code).to eq(201)
      json_body = JSON.parse(response.body)
      expect(json_body["client_id"]?).not_to be_nil
      expect(json_body["client_secret"]?).not_to be_nil
    end

    it "tells the client that it must use its secret" do
      post "/oauth/register", headers: JSON_HEADERS, body: body.to_json
      expect(JSON.parse(response.body)["token_endpoint_auth_method"]?).to eq("client_secret_basic")
    end

    it "tells the client that its secret does not expire" do
      post "/oauth/register", headers: JSON_HEADERS, body: body.to_json
      expect(JSON.parse(response.body)["client_secret_expires_at"]?).to eq(0)
    end

    context "with invalid metadata" do
      it "returns an invalid_client_metadata error with a missing client_name" do
        body.delete("client_name")
        post "/oauth/register", headers: JSON_HEADERS, body: body.to_json
        expect(JSON.parse(response.body)).to eq({"error" => "invalid_client_metadata", "error_description" => "client_name: must be present"})
      end

      it "escapes non-ASCII characters in the error description" do
        body["redirect_uris"] = "https://exämple.com/callback"
        post "/oauth/register", headers: JSON_HEADERS, body: body.to_json
        expect(JSON.parse(response.body)["error_description"]).to eq("redirect_uris: invalid URIs: https://ex\\u00E4mple.com/callback")
      end

      it "rejects a missing client_name" do
        body.delete("client_name")
        post "/oauth/register", headers: JSON_HEADERS, body: body.to_json
        expect(response.status_code).to eq(400)
      end

      it "rejects a blank client_name" do
        body["client_name"] = "    "
        post "/oauth/register", headers: JSON_HEADERS, body: body.to_json
        expect(response.status_code).to eq(400)
      end

      it "rejects a missing redirect_uris" do
        body.delete("redirect_uris")
        post "/oauth/register", headers: JSON_HEADERS, body: body.to_json
        expect(response.status_code).to eq(400)
      end

      it "rejects an invalid redirect_uri" do
        body["redirect_uris"] = "not a valid uri"
        post "/oauth/register", headers: JSON_HEADERS, body: body.to_json
        expect(response.status_code).to eq(400)
      end
    end

    it "rejects malformed JSON" do
      post "/oauth/register", headers: JSON_HEADERS, body: "{\"client_name\": \"Test Client\", "
      expect(response.status_code).to eq(400)
    end

    context "given a body that is not valid UTF-8" do
      let(invalid_body) { %Q({"client_name":"bad\xFF","redirect_uris":"https://client.example.com/callback"}) }

      pre_condition { expect(invalid_body.valid_encoding?).to be_false }

      it "rejects the body" do
        post "/oauth/register", headers: JSON_HEADERS, body: invalid_body
        expect(response.status_code).to eq(400)
      end
    end

    context "caching" do
      it "is forbidden" do
        post "/oauth/register", headers: JSON_HEADERS, body: body.to_json
        expect(caching_headers).to eq({"no-store", "no-cache"})
      end

      context "with invalid body" do
        let(body) { super.reject("client_name") }

        it "is forbidden" do
          post "/oauth/register", headers: JSON_HEADERS, body: body.to_json
          expect(caching_headers).to eq({"no-store", "no-cache"})
        end
      end
    end
  end

  describe "GET /oauth/authorize" do
    it "redirects to the login page" do
      get "/oauth/authorize", headers: HTML_HEADERS
      expect(response.status_code).to eq(401)
    end

    context "when authenticated" do
      sign_in

      let(state) { random_string }
      let(code_challenge) { random_string }
      let(query) { "client_id=#{client.client_id}&redirect_uri=#{client.redirect_uris}&response_type=code&state=#{state}&code_challenge=#{code_challenge}&code_challenge_method=S256" }

      it "renders the consent screen" do
        get "/oauth/authorize?#{query}", headers: HTML_HEADERS
        expect(response.status_code).to eq(200)
        expect(response.body).to contain(client.client_name)
        expect(response.body).to contain(state)
      end

      it "warns that the application is not verified" do
        get "/oauth/authorize?#{query}", headers: HTML_HEADERS
        expect(response.body).to contain("Ktistec hasn't verified this application")
      end

      it "warns to check the address before approving" do
        get "/oauth/authorize?#{query}", headers: HTML_HEADERS
        expect(response.body).to contain("Only approve if you recognize the address")
      end

      let(destination) { XML.parse_html(response.body).xpath_string("normalize-space(//p[contains(.,'you will be sent to')])") }

      context "with a path in the redirect URI" do
        pre_condition { expect(client.redirect_uris).to eq("https://example.com/callback") }

        it "shows the origin of the redirect URI" do
          get "/oauth/authorize?#{query}", headers: HTML_HEADERS
          expect(destination).to contain("you will be sent to https://example.com (")
        end
      end

      context "with an app-specific redirect URI" do
        before_each { client.assign(redirect_uris: "someapp://callback").save }

        it "shows the redirect URI" do
          get "/oauth/authorize?#{query}", headers: HTML_HEADERS
          expect(destination).to contain("you will be sent to someapp://callback (")
        end
      end

      context "with the out-of-band redirect URI" do
        before_each { client.assign(redirect_uris: OAuth2::Provider::Client::RedirectURI::OOB).save }

        it "says that a code will be shown" do
          get "/oauth/authorize?#{query}", headers: HTML_HEADERS
          expect(response.body).to contain("By approving, you will be shown a code to copy")
        end

        it "does not warn to check an address" do
          get "/oauth/authorize?#{query}", headers: HTML_HEADERS
          expect(response.body).not_to contain("Only approve if you recognize the address")
        end
      end

      context "with HTML-special characters" do
        before_each { client.assign(client_name: "<XSS_PAYLOAD_42>").save }

        it "HTML-escapes client_name" do
          get "/oauth/authorize?#{query}", headers: HTML_HEADERS
          expect(response.status_code).to eq(200)
          expect(response.body).not_to contain("<XSS_PAYLOAD_42>")
          expect(response.body).to contain("&lt;XSS_PAYLOAD_42&gt;")
        end
      end

      context "without a code_challenge" do
        let(query) { super.gsub(/&code_challenge=(.+?)&/, "&") }

        it "renders the consent screen" do
          get "/oauth/authorize?#{query}", headers: HTML_HEADERS
          expect(response.status_code).to eq(200)
          expect(response.body).to contain(client.client_name)
        end
      end

      context "with an invalid code_challenge_method" do
        let(query) { super.gsub("code_challenge_method=S256", "code_challenge_method=plain") }

        it "returns a bad request" do
          get "/oauth/authorize?#{query}", headers: HTML_HEADERS
          expect(response.status_code).to eq(400)
        end
      end

      context "with an invalid client_id" do
        let(query) { super.gsub("client_id=#{client.client_id}", "client_id=invalid") }

        it "returns a bad request" do
          get "/oauth/authorize?#{query}", headers: HTML_HEADERS
          expect(response.status_code).to eq(400)
        end
      end

      context "with an invalid redirect_uri" do
        let(query) { super.gsub("redirect_uri=#{client.redirect_uris}", "redirect_uri=invalid") }

        it "returns a bad request" do
          get "/oauth/authorize?#{query}", headers: HTML_HEADERS
          expect(response.status_code).to eq(400)
        end
      end

      context "with a different port in a loopback redirect URI" do
        before_each { client.assign(redirect_uris: "http://127.0.0.1:8000/callback").save }

        let(query) { super.gsub("127.0.0.1:8000", "127.0.0.1:51004") }

        it "shows the requested port" do
          get "/oauth/authorize?#{query}", headers: HTML_HEADERS
          expect(destination).to contain("you will be sent to http://127.0.0.1:51004 (")
        end
      end

      context "without a response_type" do
        let(query) { super.gsub("response_type=code", "response_type=invalid") }

        it "returns a bad request" do
          get "/oauth/authorize?#{query}", headers: HTML_HEADERS
          expect(response.status_code).to eq(400)
        end
      end

      context "with a provisional client" do
        let(client) do
          OAuth2::Provider::Client.new(
            client_id: Random::Secure.urlsafe_base64,
            client_secret: Random::Secure.urlsafe_base64,
            redirect_uris: "https://example.com/callback",
            client_name: "Provisional Client",
            scope: "mcp",
          )
        end

        before_each { OAuth2::ClientRegistration.provisional_clients.push(client) }

        # assert that the client is not persisted to the database before and after each test

        pre_condition { expect { client.reload! }.to raise_error(Ktistec::Model::NotFound) }
        post_condition { expect { client.reload! }.to raise_error(Ktistec::Model::NotFound) }

        it "renders the consent screen" do
          get "/oauth/authorize?#{query}", headers: HTML_HEADERS
          expect(response.status_code).to eq(200)
          expect(response.body).to contain(client.client_name)
        end
      end

      context "caching" do
        it "is forbidden" do
          get "/oauth/authorize?#{query}", headers: HTML_HEADERS
          expect(caching_headers).to eq({"no-store", "no-cache"})
        end

        context "with invalid query" do
          let(query) { super.gsub("client_id=#{client.client_id}", "client_id=invalid") }

          it "is forbidden" do
            get "/oauth/authorize?#{query}", headers: HTML_HEADERS
            expect(caching_headers).to eq({"no-store", "no-cache"})
          end
        end
      end
    end
  end

  describe "POST /oauth/authorize" do
    it "fails with a 401" do
      post "/oauth/authorize", headers: HTML_HEADERS, body: ""
      expect(response.status_code).to eq(401)
    end

    context "when authenticated" do
      sign_in

      let(state) { random_string }
      let(code_challenge) { random_string }
      let(body) { "client_id=#{client.client_id}&redirect_uri=#{client.redirect_uris}&response_type=code&scope=mcp&state=#{state}&code_challenge=#{code_challenge}&code_challenge_method=S256" }

      it "redirects to the client with a code" do
        post "/oauth/authorize", headers: HTML_HEADERS, body: body
        expect(response.status_code).to eq(302)
        expect(response.headers["Location"]).to match(%r|code=[a-zA-Z0-9+/_-]+|)
        expect(response.headers["Location"]).to contain("state=#{state}")
      end

      context "with a blank state" do
        let(state) { "" }

        it "omits the state" do
          post "/oauth/authorize", headers: HTML_HEADERS, body: body
          expect(response.headers["Location"]).not_to contain("state=")
        end
      end

      context "with a query in the redirect URI" do
        before_each { client.assign(redirect_uris: "https://example.com/callback?name=bob").save }

        it "retains the query" do
          post "/oauth/authorize", headers: HTML_HEADERS, body: body
          expect(response.headers["Location"]).to contain("?name=bob")
        end

        context "when denied" do
          let(body) { super + "&deny=1" }

          it "retains the query" do
            post "/oauth/authorize", headers: HTML_HEADERS, body: body
            expect(response.headers["Location"]).to contain("?name=bob")
          end
        end
      end

      context "with the out-of-band redirect URI" do
        before_each { client.assign(redirect_uris: OAuth2::Provider::Client::RedirectURI::OOB).save }

        let(code_nodes) { XML.parse_html(response.body).xpath_nodes("//*[@id='authorization-code']") }

        it "shows the code" do
          post "/oauth/authorize", headers: HTML_HEADERS, body: body
          expect(OAuth2Controller.authorization_codes.has_key?({client.client_id, code_nodes.first.content})).to be_true
        end

        it "says to copy the code into the client" do
          post "/oauth/authorize", headers: HTML_HEADERS, body: body
          expect(response.body).to contain("Copy this code into")
        end

        context "when denied" do
          let(body) { super + "&deny=1" }

          it "says that access was denied" do
            post "/oauth/authorize", headers: HTML_HEADERS, body: body
            expect(response.body).to contain("You denied")
          end
        end
      end

      context "with an encoded character in the redirect URI" do
        before_each { client.assign(redirect_uris: "https://example.com/my%20app/callback").save }

        let(body) { super.gsub(client.redirect_uris, URI.encode_www_form(client.redirect_uris)) }

        it "does not encode it again" do
          post "/oauth/authorize", headers: HTML_HEADERS, body: body
          expect(response.headers["Location"]).to contain("/my%20app/callback?")
        end
      end

      context "without a code_challenge" do
        let(body) { super.gsub(/&code_challenge=(.+?)&/, "&") }

        it "redirects with a code" do
          post "/oauth/authorize", headers: HTML_HEADERS, body: body
          expect(response.status_code).to eq(302)
          expect(response.headers["Location"]).to match(%r|code=[a-zA-Z0-9+/_-]+|)
          expect(response.headers["Location"]).to contain("state=#{state}")
        end
      end

      context "with an invalid code_challenge_method" do
        let(body) { super.gsub("code_challenge_method=S256", "code_challenge_method=plain") }

        it "returns a bad request" do
          post "/oauth/authorize", headers: HTML_HEADERS, body: body
          expect(response.status_code).to eq(400)
        end
      end

      context "with an invalid client_id" do
        let(body) { super.gsub("client_id=#{client.client_id}", "client_id=invalid") }

        it "returns a bad request" do
          post "/oauth/authorize", headers: HTML_HEADERS, body: body
          expect(response.status_code).to eq(400)
        end
      end

      context "with an invalid redirect_uri" do
        let(body) { super.gsub("redirect_uri=#{client.redirect_uris}", "redirect_uri=invalid") }

        it "returns a bad request" do
          post "/oauth/authorize", headers: HTML_HEADERS, body: body
          expect(response.status_code).to eq(400)
        end
      end

      context "with a different port in a loopback redirect URI" do
        before_each { client.assign(redirect_uris: "http://127.0.0.1:8000/callback").save }

        let(body) { super.gsub("127.0.0.1:8000", "127.0.0.1:51004") }

        it "redirects to the requested port" do
          post "/oauth/authorize", headers: HTML_HEADERS, body: body
          expect(response.headers["Location"]?).to match(%r|^http://127\.0\.0\.1:51004/callback\?code=|)
        end
      end

      context "without a response_type" do
        let(body) { super.gsub("response_type=code", "response_type=invalid") }

        it "returns a bad request" do
          post "/oauth/authorize", headers: HTML_HEADERS, body: body
          expect(response.status_code).to eq(400)
        end
      end

      context "with a provisional client" do
        let(client) do
          OAuth2::Provider::Client.new(
            client_id: Random::Secure.urlsafe_base64,
            client_secret: Random::Secure.urlsafe_base64,
            redirect_uris: "https://example.com/callback",
            client_name: "Provisional Client",
            scope: "mcp",
          )
        end

        before_each { OAuth2::ClientRegistration.provisional_clients.push(client) }

        it "promotes it to a permanent client" do
          post "/oauth/authorize", headers: HTML_HEADERS, body: body
          expect(OAuth2::ClientRegistration.provisional_clients).not_to have(client)
          expect(client.reload!).to eq(client)
        end

        context "when denied" do
          let(body) { super + "&deny=1" }

          it "redirects to the client with an error" do
            post "/oauth/authorize", headers: HTML_HEADERS, body: body
            expect(response.status_code).to eq(302)
            expect(response.headers["Location"]).to contain("error=access_denied")
            expect(response.headers["Location"]).to contain("state=#{state}")
          end

          it "deletes and does not promote the provisional client" do
            post "/oauth/authorize", headers: HTML_HEADERS, body: body
            expect(OAuth2::ClientRegistration.provisional_clients).not_to have(client)
            expect { client.reload! }.to raise_error(Ktistec::Model::NotFound)
          end
        end
      end

      context "caching" do
        it "is forbidden" do
          post "/oauth/authorize", headers: HTML_HEADERS, body: body
          expect(caching_headers).to eq({"no-store", "no-cache"})
        end

        context "with invalid body" do
          let(body) { super.gsub("client_id=#{client.client_id}", "client_id=invalid") }

          it "is forbidden" do
            post "/oauth/authorize", headers: HTML_HEADERS, body: body
            expect(caching_headers).to eq({"no-store", "no-cache"})
          end
        end
      end
    end
  end

  let_create(oauth2_provider_client, named: client)

  describe "POST /oauth/token" do
    let(account) { register }

    let(code) { "test_code" }

    let(code_verifier) { "a_very_long_and_unguessable_string_for_pkce" }
    let(code_challenge) { Base64.urlsafe_encode(Digest::SHA256.digest(code_verifier), padding: false) }

    let_create(oauth2_provider_client, named: test_client)
    let_create(oauth2_provider_client, named: other_client)

    let(issued_to) { test_client }

    def make_authorization_code(redirect_uri = "https://example.com/callback", code_challenge = code_challenge, code_challenge_method = "S256", expires_at = Time.utc + 1.minute, scope = "mcp")
      OAuth2Controller::AuthorizationCode.new(
        account_id: account.id.not_nil!,
        redirect_uri: redirect_uri,
        code_challenge: code_challenge,
        code_challenge_method: code_challenge_method,
        expires_at: expires_at,
        scope: scope,
      )
    end

    let(auth_code) { make_authorization_code }

    before_each { OAuth2Controller.authorization_codes[{issued_to.client_id, code}] = auth_code }

    context "with a URL-encoded body" do
      let(body) { "grant_type=authorization_code&code=#{code}&client_id=#{test_client.client_id}&client_secret=#{test_client.client_secret}&redirect_uri=#{auth_code.redirect_uri}&code_verifier=#{code_verifier}" }

      it "returns an access token" do
        expect { post "/oauth/token", headers: HTML_HEADERS, body: body }.to change { OAuth2::Provider::AccessToken.count }.by(1)
        expect(response.status_code).to eq(200)
        json_body = JSON.parse(response.body)
        expect(json_body["access_token"]?).not_to be_nil
        expect(json_body["token_type"]?).to eq("Bearer")
        expect(json_body["created_at"]?.try(&.as_i64)).to be_close(Time.utc.to_unix, delta: 2)
        expect(json_body["expires_in"]?).to eq(3600 * 24 * 30)
      end

      context "with requested scope" do
        let(auth_code) { make_authorization_code(scope: "read write follow push") }

        it "returns token with the requested scope" do
          post "/oauth/token", headers: HTML_HEADERS, body: body
          expect(response.status_code).to eq(200)
          json_body = JSON.parse(response.body)
          expect(json_body["scope"]?).to eq("read write follow push")
        end
      end

      it "updates the client's last_accessed_at timestamp" do
        expect { post "/oauth/token", headers: HTML_HEADERS, body: body }.to change { test_client.reload!.last_accessed_at }.from(nil)
        expect(test_client.reload!.last_accessed_at).to be_close(Time.utc, delta: 1.second)
      end

      it "deletes the authorization code after use" do
        post "/oauth/token", headers: HTML_HEADERS, body: body
        expect(OAuth2Controller.authorization_codes.has_key?({issued_to.client_id, code})).to be_false
      end

      context "with basic authentication" do
        let(credentials) { Base64.strict_encode("#{test_client.client_id}:#{test_client.client_secret}") }

        let(body) { super.gsub(/client_secret=#{test_client.client_secret}/, "client_secret=invalid").gsub("client_id=#{test_client.client_id}", "client_id=invalid") }

        let(headers) { HTML_HEADERS.dup.add("Authorization", "Basic #{credentials}") }

        it "returns an access token" do
          expect { post "/oauth/token", headers: headers, body: body }.to change { OAuth2::Provider::AccessToken.count }.by(1)
          expect(response.status_code).to eq(200)
          json_body = JSON.parse(response.body)
          expect(json_body["access_token"]?).not_to be_nil
          expect(json_body["token_type"]?).to eq("Bearer")
          expect(json_body["expires_in"]?).to eq(3600 * 24 * 30)
        end

        context "and invalid credentials" do
          let(credentials) { Base64.strict_encode("invalid_client:invalid_secret") }

          it "returns an error" do
            post "/oauth/token", headers: headers, body: body
            expect(response.status_code).to eq(401)
          end

          it "issues a challenge" do
            post "/oauth/token", headers: headers, body: body
            expect(response.headers["WWW-Authenticate"]?).to eq(%q|Basic realm="oauth"|)
          end

          it "exposes the challenge to cross-origin clients" do
            post "/oauth/token", headers: headers, body: body
            expect(response.headers["Access-Control-Expose-Headers"]?).to eq("WWW-Authenticate")
          end
        end

        context "and credentials without a colon" do
          let(credentials) { Base64.strict_encode(test_client.client_id) }

          it "returns an error" do
            post "/oauth/token", headers: headers, body: body
            expect(response.status_code).to eq(401)
          end
        end

        context "and credentials that are not base64" do
          let(credentials) { "!!!" }

          it "returns an error" do
            post "/oauth/token", headers: headers, body: body
            expect(response.status_code).to eq(401)
          end
        end

        context "and a code issued to another client" do
          let(issued_to) { other_client }

          pre_condition { expect(other_client.client_id).not_to eq(test_client.client_id) }

          it "returns an error" do
            post "/oauth/token", headers: headers, body: body
            expect(response.status_code).to eq(400)
          end

          it "does not return an access token" do
            expect { post "/oauth/token", headers: headers, body: body }.not_to change { OAuth2::Provider::AccessToken.count }
          end
        end
      end

      it "returns an error with an invalid grant_type" do
        post "/oauth/token", headers: HTML_HEADERS, body: body.gsub("grant_type=authorization_code", "grant_type=invalid")
        expect(response.status_code).to eq(400)
      end

      it "returns an error without a code" do
        post "/oauth/token", headers: HTML_HEADERS, body: body.gsub("code=#{code}&", "")
        expect(response.status_code).to eq(400)
      end

      it "returns an error with an invalid code" do
        post "/oauth/token", headers: HTML_HEADERS, body: body.gsub("code=#{code}", "code=invalid")
        expect(response.status_code).to eq(400)
      end

      it "returns an invalid_grant error with an invalid code" do
        post "/oauth/token", headers: HTML_HEADERS, body: body.gsub("code=#{code}", "code=invalid")
        expect(JSON.parse(response.body)).to eq({"error" => "invalid_grant", "error_description" => "Invalid `code`"})
      end

      it "returns an invalid_request error without a grant_type" do
        post "/oauth/token", headers: HTML_HEADERS, body: body.gsub("grant_type=authorization_code&", "")
        expect(JSON.parse(response.body)).to eq({"error" => "invalid_request", "error_description" => "`grant_type` is required"})
      end

      context "given an expired code" do
        let(auth_code) { make_authorization_code(expires_at: Time.utc - 1.minute) }

        it "returns an error" do
          post "/oauth/token", headers: HTML_HEADERS, body: body
          expect(response.status_code).to eq(400)
        end
      end

      it "returns an invalid_client error with an unknown client_id" do
        post "/oauth/token", headers: HTML_HEADERS, body: body.gsub("client_id=#{test_client.client_id}", "client_id=invalid")
        expect(JSON.parse(response.body)).to eq({"error" => "invalid_client", "error_description" => "Invalid `client_id`"})
      end

      it "returns an error with an unknown client_id" do
        post "/oauth/token", headers: HTML_HEADERS, body: body.gsub("client_id=#{test_client.client_id}", "client_id=invalid")
        expect(response.status_code).to eq(400)
      end

      it "returns an error with an invalid client_secret" do
        post "/oauth/token", headers: HTML_HEADERS, body: body.gsub(/client_secret=([^&]+)/, "client_secret=invalid")
        expect(response.status_code).to eq(401)
      end

      it "issues a challenge with an invalid client_secret" do
        post "/oauth/token", headers: HTML_HEADERS, body: body.gsub(/client_secret=([^&]+)/, "client_secret=invalid")
        expect(response.headers["WWW-Authenticate"]?).to eq(%q|Basic realm="oauth"|)
      end

      it "returns an error with a mismatched redirect_uri" do
        post "/oauth/token", headers: HTML_HEADERS, body: body.gsub("redirect_uri=#{auth_code.redirect_uri}", "redirect_uri=https://attacker.com")
        expect(response.status_code).to eq(400)
      end

      it "returns an error with an invalid code_verifier" do
        post "/oauth/token", headers: HTML_HEADERS, body: body.gsub("code_verifier=#{code_verifier}", "code_verifier=invalid")
        expect(response.status_code).to eq(400)
      end
    end

    context "with a JSON body" do
      let(body) { {grant_type: "authorization_code", code: code, client_id: test_client.client_id, client_secret: test_client.client_secret, redirect_uri: auth_code.redirect_uri, code_verifier: code_verifier}.to_json }

      it "returns an access token" do
        expect { post "/oauth/token", headers: JSON_HEADERS, body: body }.to change { OAuth2::Provider::AccessToken.count }.by(1)
        expect(response.status_code).to eq(200)
        json_body = JSON.parse(response.body)
        expect(json_body["access_token"]?).not_to be_nil
        expect(json_body["token_type"]?).to eq("Bearer")
        expect(json_body["expires_in"]?).to eq(3600 * 24 * 30)
      end

      context "with requested scope" do
        let(auth_code) { make_authorization_code(scope: "read write follow push") }

        it "returns token with the requested scope" do
          post "/oauth/token", headers: JSON_HEADERS, body: body
          expect(response.status_code).to eq(200)
          json_body = JSON.parse(response.body)
          expect(json_body["scope"]?).to eq("read write follow push")
        end
      end

      it "updates the client's last_accessed_at timestamp" do
        expect { post "/oauth/token", headers: JSON_HEADERS, body: body }.to change { test_client.reload!.last_accessed_at }.from(nil)
        expect(test_client.reload!.last_accessed_at).to be_close(Time.utc, delta: 1.second)
      end

      it "deletes the authorization code after use" do
        post "/oauth/token", headers: JSON_HEADERS, body: body
        expect(OAuth2Controller.authorization_codes.has_key?({issued_to.client_id, code})).to be_false
      end

      it "returns an error with invalid JSON" do
        post "/oauth/token", headers: JSON_HEADERS, body: "{invalid json"
        expect(response.status_code).to eq(400)
      end
    end

    context "given a code from a login that did not use PKCE" do
      let(auth_code) { make_authorization_code(code_challenge: nil, code_challenge_method: nil) }
      let(body) { "grant_type=authorization_code&code=#{code}&client_id=#{test_client.client_id}&client_secret=#{test_client.client_secret}&redirect_uri=#{auth_code.redirect_uri}" }

      it "accepts the client secret alone" do
        expect { post "/oauth/token", headers: HTML_HEADERS, body: body }.to change { OAuth2::Provider::AccessToken.count }.by(1)
        expect(response.status_code).to eq(200)
        json_body = JSON.parse(response.body)
        expect(json_body["access_token"]?).not_to be_nil
        expect(json_body["token_type"]?).to eq("Bearer")
        expect(json_body["expires_in"]?).to eq(3600 * 24 * 30)
      end

      context "but a code_verifier from a login that did" do
        let(body) { super + "&code_verifier=#{code_verifier}" }

        it "does not return an access token" do
          expect { post "/oauth/token", headers: HTML_HEADERS, body: body }.not_to change { OAuth2::Provider::AccessToken.count }
        end

        it "rejects the mismatch" do
          post "/oauth/token", headers: HTML_HEADERS, body: body
          expect(response.status_code).to eq(400)
        end

        it "uses up the code" do
          post "/oauth/token", headers: HTML_HEADERS, body: body
          expect(OAuth2Controller.authorization_codes.has_key?({issued_to.client_id, code})).to be_false
        end
      end
    end

    context "given a code from a login that used PKCE" do
      let(auth_code) { make_authorization_code(code_challenge: code_challenge, code_challenge_method: "S256") }

      context "and its code_verifier but no client secret" do
        let(body) { "grant_type=authorization_code&code=#{code}&client_id=#{test_client.client_id}&redirect_uri=#{auth_code.redirect_uri}&code_verifier=#{code_verifier}" }

        it "does not return an access token" do
          expect { post "/oauth/token", headers: HTML_HEADERS, body: body }.not_to change { OAuth2::Provider::AccessToken.count }
        end

        it "rejects the client" do
          post "/oauth/token", headers: HTML_HEADERS, body: body
          expect(response.status_code).to eq(401)
        end

        it "does not use up the code" do
          post "/oauth/token", headers: HTML_HEADERS, body: body
          expect(OAuth2Controller.authorization_codes.has_key?({issued_to.client_id, code})).to be_true
        end
      end
    end

    context "caching" do
      let(body) { "grant_type=authorization_code&code=#{code}&client_id=#{test_client.client_id}&client_secret=#{test_client.client_secret}&redirect_uri=#{auth_code.redirect_uri}&code_verifier=#{code_verifier}" }

      it "is forbidden" do
        post "/oauth/token", headers: HTML_HEADERS, body: body
        expect(caching_headers).to eq({"no-store", "no-cache"})
      end

      context "with invalid body" do
        let(body) { super.gsub("code=#{code}", "code=invalid") }

        it "is forbidden" do
          post "/oauth/token", headers: HTML_HEADERS, body: body
          expect(caching_headers).to eq({"no-store", "no-cache"})
        end
      end
    end
  end
end
