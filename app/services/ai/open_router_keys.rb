require "net/http"

module AI
  # Mints per-account keys for the allowance design. Separate from OpenRouterProvider:
  # this holds credentials that answer questions should not reach.
  class OpenRouterKeys
    HOST = "openrouter.ai".freeze
    API_KEY_ENV = "OPENROUTER_PROVISIONING_KEY".freeze
    # Monthly resets match billing; omitting it means a limit that never resets.
    LIMIT_RESET = "monthly".freeze

    Minted = Data.define(:secret, :hash, :name, :limit, :limit_reset)

    def self.mint(name:, limit:)
      key = ENV[API_KEY_ENV]
      raise Provider::MissingApiKey, "set #{API_KEY_ENV} to provision per-account keys" if key.blank?

      payload = post(key, { name: name, limit: limit, limit_reset: LIMIT_RESET })
      secret = payload["key"]
      raise Provider::RequestFailed, "OpenRouter minted no key" if secret.blank?

      meta = payload["data"] || {}
      Minted.new(secret: secret, hash: meta["hash"], name: meta["name"],
                 limit: meta["limit"], limit_reset: meta["limit_reset"])
    end

    # The response body carries the secret, so it never reaches an exception
    # message the way the provider's does.
    def self.post(key, body)
      uri = URI("https://#{HOST}/api/v1/keys")
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      request = Net::HTTP::Post.new(uri, "Content-Type" => "application/json",
                                         "Authorization" => "Bearer #{key}")
      request.body = body.to_json
      response = http.request(request)
      raise Provider::RequestFailed, "OpenRouter key creation failed: HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body)
    end
    private_class_method :post
  end
end
