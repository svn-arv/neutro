module AI
  # Test double for the provisioning API. dotenv loads .env in test too, so the
  # guard against real keys must be in code.
  class FakeKeys
    def self.mint(name:, limit:)
      OpenRouterKeys::Minted.new(
        secret: "fake-provisioned-#{name.parameterize}",
        hash: "fake-hash-#{name.parameterize}",
        name: name,
        limit: limit,
        limit_reset: OpenRouterKeys::LIMIT_RESET
      )
    end
  end
end
