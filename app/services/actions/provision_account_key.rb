module Actions
  # Provisions an upstream key so the account's spend is isolated (402 on overages
  # hits only them) rather than shared.
  class ProvisionAccountKey
    def self.call(account:, limit:, minter: nil)
      return nil if account.ai_api_key.present?

      minted = (minter || self.minter).mint(name: name_for(account), limit: limit)
      account.update!(ai_api_key: minted.secret)
      minted
    end

    # Tests use FakeKeys regardless of .env. dotenv loads .env in test too, so the
    # guard must be in code.
    def self.minter(env = Rails.env)
      env.test? ? AI::FakeKeys : AI::OpenRouterKeys
    end

    # Subdomain identifies the account now; id survives renames.
    def self.name_for(account)
      "neutro #{account.subdomain} ##{account.id}"
    end
  end
end
