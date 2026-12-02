# Deployment-wide settings, cached and runtime-changeable; not for tenant config.
class Setting < RailsSettings::Base
  cache_prefix { "v1" }

  # Default for accounts without named adapter. Fresh DB has no row and boots.
  field :ai_default_provider, default: "openrouter"

  # Zero divides by zero in Chunker and raises on every embed. The hash is written twice
  # because the gem mutates what it is given, so the two fields cannot share one.
  field :chunk_max_tokens, type: :integer, default: 512,
        validates: { presence: true, numericality: { only_integer: true, greater_than: 0 } }
  field :chunk_chars_per_token, type: :integer, default: 4,
        validates: { presence: true, numericality: { only_integer: true, greater_than: 0 } }
end
