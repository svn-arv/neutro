class GiveAccountsTheirOwnAIKey < ActiveRecord::Migration[8.1]
  def change
    # Kept out of ai_config so the secret is encrypted while the rest of that
    # JSONB stays plaintext and queryable. Encrypted values are the ciphertext
    # envelope rather than the key, so :text, not a key-sized :string.
    #
    # Nullable: an account without one falls back to the deployment's key, which
    # is what every account does until a paid subscription mints its own.
    add_column :accounts, :ai_api_key, :text
  end
end
