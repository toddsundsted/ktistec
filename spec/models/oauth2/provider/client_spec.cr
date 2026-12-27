require "../../../../src/models/oauth2/provider/access_token"
require "../../../../src/models/oauth2/provider/client"
require "../../../spec_helper/base"
require "../../../spec_helper/factory"

Spectator.describe OAuth2::Provider::Client do
  setup_spec

  let(account) { register }

  let_create!(oauth2_provider_client, named: client)

  let_create!(oauth2_provider_access_token, named: access_token, client: client, account: account)

  it "has many access tokens" do
    expect(client.access_tokens.first).to be_a(OAuth2::Provider::AccessToken)
  end

  describe "#registered_redirect_uri?" do
    before_each { client.assign(redirect_uris: "https://example.com/callback https://app.example.com/auth") }

    it "matches each registered URI" do
      ["https://example.com/callback", "https://app.example.com/auth"].each do |uri|
        expect(client.registered_redirect_uri?(uri)).to be_true, "expected #{uri.inspect} to match"
      end
    end

    context "given an unacceptable redirect URI" do
      before_each { client.assign(redirect_uris: "javascript://example.com/callback") }

      it "does not match" do
        expect(client.registered_redirect_uri?("javascript://example.com/callback")).to be_false
      end
    end

    context "given a loopback redirect URI" do
      before_each { client.assign(redirect_uris: "http://127.0.0.1:8000/callback") }

      it "does not match a malformed URI" do
        expect(client.registered_redirect_uri?("http://127.0.0.1:port/callback")).to be_false
      end
    end

    context "given a localhost redirect URI" do
      before_each { client.assign(redirect_uris: "http://localhost:8000/callback") }

      it "matches any port" do
        expect(client.registered_redirect_uri?("http://localhost:51004/callback")).to be_true
      end
    end
  end

  describe "validations" do
    it "validates client name is present" do
      client.assign(client_name: "   ")
      expect(client.valid?).to be_false
      expect(client.errors.keys).to contain("client_name")
    end

    it "validates redirect URIs is present" do
      client.assign(redirect_uris: "   ")
      expect(client.valid?).to be_false
      expect(client.errors.keys).to contain("redirect_uris")
    end

    it "validates redirect URIs have valid format" do
      client.assign(redirect_uris: "invalid-uri")
      expect(client.valid?).to be_false
      expect(client.errors.keys).to contain("redirect_uris")
    end

    it "validates redirect URIs have scheme" do
      client.assign(redirect_uris: "//example.com/callback")
      expect(client.valid?).to be_false
      expect(client.errors.keys).to contain("redirect_uris")
    end

    it "validates redirect URIs have host" do
      client.assign(redirect_uris: "https:///callback")
      expect(client.valid?).to be_false
      expect(client.errors.keys).to contain("redirect_uris")
    end

    it "validates multiple redirect URIs" do
      client.assign(redirect_uris: "https://example.com/callback invalid-uri https://app.example.com/auth")
      expect(client.valid?).to be_false
      expect(client.errors.keys).to contain("redirect_uris")
    end

    it "accepts valid redirect URIs" do
      client.assign(redirect_uris: "https://example.com/callback https://app.example.com/auth")
      expect(client.valid?).to be_true
    end

    it "accepts the out-of-band redirect URI" do
      client.assign(redirect_uris: "urn:ietf:wg:oauth:2.0:oob")
      expect(client.valid?).to be_true
    end
  end

  describe "normalizations" do
    it "normalizes redirect URIs to single spaces" do
      client.assign(redirect_uris: "https://example.com/callback    https://app.example.com/auth  https://third.com").save
      expect(client.redirect_uris).to eq("https://example.com/callback https://app.example.com/auth https://third.com")
    end

    it "trims leading and trailing whitespace" do
      client.assign(redirect_uris: "  https://example.com/callback https://app.example.com/auth  ").save
      expect(client.redirect_uris).to eq("https://example.com/callback https://app.example.com/auth")
    end
  end

  describe "#destroy" do
    it "destroys associated access tokens" do
      token_id = access_token.id
      expect { client.destroy }.to change { OAuth2::Provider::AccessToken.count }.by(-1)
      expect(OAuth2::Provider::AccessToken.find?(token_id)).to be_nil
    end
  end
end

Spectator.describe OAuth2::Provider::Client::RedirectURI do
  describe ".parse?" do
    it "returns the redirect URI" do
      expect(described_class.parse?("https://example.com/callback?name=bob").try(&.value)).to eq("https://example.com/callback?name=bob")
    end

    it "accepts a loopback address" do
      expect(described_class.parse?("http://[::1]:61023/callback").try(&.value)).to eq("http://[::1]:61023/callback")
    end

    it "accepts a private-use scheme with a host" do
      expect(described_class.parse?("someapp://callback").try(&.value)).to eq("someapp://callback")
    end

    it "accepts a private-use scheme with only an absolute path" do
      expect(described_class.parse?("com.example.app:/callback").try(&.value)).to eq("com.example.app:/callback")
    end

    it "rejects a private-use scheme without a host or an absolute path" do
      ["com.example.app:callback", "com.example.app://"].each do |uri|
        expect(described_class.parse?(uri)).to be_nil, "expected #{uri.inspect} to be rejected"
      end
    end

    it "rejects script, data and other unsafe schemes" do
      ["javascript", "JavaScript", "vbscript", "data", "file", "blob", "about"].each do |scheme|
        ["#{scheme}://example.com/callback", "#{scheme}:/callback"].each do |uri|
          expect(described_class.parse?(uri)).to be_nil, "expected #{uri.inspect} to be rejected"
        end
      end
    end

    it "rejects http to a remote host" do
      expect(described_class.parse?("http://example.com/callback")).to be_nil
    end

    it "accepts the out-of-band redirect URI" do
      expect(described_class.parse?("urn:ietf:wg:oauth:2.0:oob").try(&.value)).to eq("urn:ietf:wg:oauth:2.0:oob")
    end

    it "accepts percent-encoded characters" do
      expect(described_class.parse?("https://example.com/caf%C3%A9").try(&.value)).to eq("https://example.com/caf%C3%A9")
    end

    it "rejects an invalid port" do
      expect(described_class.parse?("https://example.com:port/callback")).to be_nil
    end

    it "rejects a fragment" do
      ["https://example.com/callback#fragment", "https://example.com/callback#"].each do |uri|
        expect(described_class.parse?(uri)).to be_nil, "expected #{uri.inspect} to be rejected"
      end
    end

    it "rejects whitespace" do
      [" https://example.com/", "https://example.com/ ", "https://example.com/a b", "https://example.com/a\tb", "https://example.com/a\r\nb"].each do |uri|
        expect(described_class.parse?(uri)).to be_nil, "expected #{uri.inspect} to be rejected"
      end
    end

    it "rejects control characters" do
      ["https://example.com/a\u0000b", "https://example.com/a\u001bb", "https://example.com/a\u007fb"].each do |uri|
        expect(described_class.parse?(uri)).to be_nil, "expected #{uri.inspect} to be rejected"
      end
    end

    it "rejects non-ASCII characters" do
      ["https://example.com/café", "https://exämple.com/", "https://example.com/\u202Eb", "https://example.com/\xFF"].each do |uri|
        expect(described_class.parse?(uri)).to be_nil, "expected #{uri.inspect} to be rejected"
      end
    end

    it "rejects a backslash" do
      expect(described_class.parse?("https://example.com\\@example.org/callback")).to be_nil
    end
  end

  describe "#matches?" do
    def matches?(uri, other)
      described_class.parse?(uri).not_nil!.matches?(described_class.parse?(other).not_nil!)
    end

    context "given a remote URI" do
      it "matches an identical URI" do
        expect(matches?("https://example.com/callback", "https://example.com/callback")).to be_true
      end

      it "does not match a scheme in a different case" do
        expect(matches?("https://example.com/callback", "HTTPS://example.com/callback")).to be_false
      end

      it "does not match a different port" do
        expect(matches?("https://example.com/callback", "https://example.com:8000/callback")).to be_false
      end
    end

    context "given a loopback URI" do
      it "matches an identical URI" do
        expect(matches?("http://localhost/callback", "http://localhost/callback")).to be_true
      end

      it "matches a different port" do
        [
          {"http://localhost/callback", "http://localhost:8000/callback"},
          {"http://127.0.0.1:8000/callback", "http://127.0.0.1:51004/callback"},
          {"http://[::1]:8000/callback", "http://[::1]:51004/callback"},
        ].each do |uri, other|
          expect(matches?(uri, other)).to be_true, "expected #{uri.inspect} to match #{other.inspect}"
        end
      end

      it "does not match if any other component is different" do
        [
          "HTTP://127.0.0.1:51004/callback",
          "http://localhost:51004/callback",
          "http://bob@127.0.0.1:51004/callback",
          "http://127.0.0.1:51004/callback?name=bob",
          "http://127.0.0.1:51004/other",
        ].each do |uri|
          expect(matches?("http://127.0.0.1:8000/callback", uri)).to be_false, "expected #{uri.inspect} not to match"
        end
      end

      context "with an https scheme" do
        it "does not match a different port" do
          expect(matches?("https://127.0.0.1:8000/callback", "https://127.0.0.1:51004/callback")).to be_false
        end
      end
    end
  end
end
