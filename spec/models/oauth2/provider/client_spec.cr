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

  describe ".parse_redirect_uri?" do
    it "returns the parsed URI" do
      expect(described_class.parse_redirect_uri?("https://example.com/callback?name=bob")).to eq(URI.parse("https://example.com/callback?name=bob"))
    end

    it "accepts a loopback address" do
      expect(described_class.parse_redirect_uri?("http://[::1]:61023/callback")).to eq(URI.parse("http://[::1]:61023/callback"))
    end

    it "accepts a private-use scheme" do
      expect(described_class.parse_redirect_uri?("someapp://callback")).to eq(URI.parse("someapp://callback"))
    end

    it "accepts percent-encoded characters" do
      expect(described_class.parse_redirect_uri?("https://example.com/caf%C3%A9")).to eq(URI.parse("https://example.com/caf%C3%A9"))
    end

    it "rejects an invalid port" do
      expect(described_class.parse_redirect_uri?("https://example.com:port/callback")).to be_nil
    end

    it "rejects a fragment" do
      ["https://example.com/callback#fragment", "https://example.com/callback#"].each do |uri|
        expect(described_class.parse_redirect_uri?(uri)).to be_nil, "expected #{uri.inspect} to be rejected"
      end
    end

    it "rejects whitespace" do
      [" https://example.com/", "https://example.com/ ", "https://example.com/a b", "https://example.com/a\tb", "https://example.com/a\r\nb"].each do |uri|
        expect(described_class.parse_redirect_uri?(uri)).to be_nil, "expected #{uri.inspect} to be rejected"
      end
    end

    it "rejects control characters" do
      ["https://example.com/a\u0000b", "https://example.com/a\u001bb", "https://example.com/a\u007fb"].each do |uri|
        expect(described_class.parse_redirect_uri?(uri)).to be_nil, "expected #{uri.inspect} to be rejected"
      end
    end

    it "rejects non-ASCII characters" do
      ["https://example.com/café", "https://exämple.com/", "https://example.com/\u202Eb", "https://example.com/\xFF"].each do |uri|
        expect(described_class.parse_redirect_uri?(uri)).to be_nil, "expected #{uri.inspect} to be rejected"
      end
    end

    it "rejects a backslash" do
      expect(described_class.parse_redirect_uri?("https://example.com\\@example.org/callback")).to be_nil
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
