require "../../../src/models/task/clean_oauth"

require "../../spec_helper/base"
require "../../spec_helper/factory"

Spectator.describe Task::CleanOauth do
  setup_spec

  describe "#perform" do
    let_create!(account)
    let_create!(oauth2_provider_client, named: client)

    context "when expired tokens exist" do
      let_create!(
        oauth2_provider_access_token,
        named: expired_token,
        client: client,
        account: account,
        token: "expired_token",
        expires_at: 1.day.ago,
      )
      let_create!(
        oauth2_provider_access_token,
        named: valid_token,
        client: client,
        account: account,
        token: "valid_token",
        expires_at: 1.day.from_now,
      )

      it "deletes expired access tokens" do
        subject.perform
        expect(OAuth2::Provider::AccessToken.all).to contain_exactly(valid_token)
      end
    end
  end
end
