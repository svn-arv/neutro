require "test_helper"

module Actions
  class ProvisionAccountKeyTest < ActiveSupport::TestCase
    setup do
      @account = Account.create!(name: "Acme", subdomain: "acme")
    end

    test "an account gets a key of its own, stored encrypted" do
      Actions::ProvisionAccountKey.call(account: @account, limit: 5)

      assert @account.reload.ai_api_key.present?
      stored = Account.connection.select_value(
        Account.sanitize_sql([ "SELECT ai_api_key FROM accounts WHERE id = ?", @account.id ])
      )
      assert_not_equal @account.ai_api_key, stored, "the column holds ciphertext, not the key"
    end

    # The upstream shows a secret once; a second key leaves the first orphaned and billable.
    test "an account that already has a key is left alone" do
      Actions::ProvisionAccountKey.call(account: @account, limit: 5)
      first = @account.reload.ai_api_key

      Actions::ProvisionAccountKey.call(account: @account, limit: 5)

      assert_equal first, @account.reload.ai_api_key
    end

    # Enforced upstream so tenants run out in isolation; without the limit this spends the shared credit.
    test "the key carries the account's limit and resets monthly" do
      minted = Actions::ProvisionAccountKey.call(account: @account, limit: 5)

      assert_equal 5, minted.limit
      assert_equal "monthly", minted.limit_reset
    end

    test "the key is named after the account, so a dashboard row is traceable" do
      minted = Actions::ProvisionAccountKey.call(account: @account, limit: 5)

      assert_match @account.subdomain, minted.name
      assert_match @account.id.to_s, minted.name
    end

    # dotenv loads .env in test, so without this guard the suite would mint real, billable keys.
    test "a test run cannot mint a real key, whatever the environment holds" do
      assert_equal AI::FakeKeys, Actions::ProvisionAccountKey.minter

      minted = Actions::ProvisionAccountKey.call(account: @account, limit: 5)
      assert_match(/fake/, minted.secret)
    end

    test "outside test the real upstream is used" do
      assert_equal AI::OpenRouterKeys,
                   Actions::ProvisionAccountKey.minter(ActiveSupport::StringInquirer.new("production"))
    end

    # Falling back to the deployment key would put this tenant's spend on the
    # shared allowance, which is the exact thing per-account keys exist to stop.
    test "a missing provisioning key fails loudly rather than leaving the account sharing" do
      with_env("OPENROUTER_PROVISIONING_KEY" => nil) do
        assert_raises(AI::Provider::MissingApiKey) do
          AI::OpenRouterKeys.mint(name: "acme", limit: 5)
        end
      end
    end
  end
end
