require "test_helper"

class AccountTest < ActiveSupport::TestCase
  def valid_attributes(overrides = {})
    { name: "Acme", subdomain: "acme" }.merge(overrides)
  end

  test "valid with a name and subdomain" do
    assert Account.new(valid_attributes).valid?
  end

  test "requires name and subdomain" do
    assert_not Account.new(valid_attributes(name: nil)).valid?
    assert_not Account.new(valid_attributes(subdomain: nil)).valid?
  end

  test "normalizes subdomain to lowercase" do
    account = Account.create!(valid_attributes(subdomain: "AcMe"))
    assert_equal "acme", account.subdomain
  end

  test "rejects malformed subdomains" do
    [ "-acme", "acme-", "ac_me", "a", "has space" ].each do |bad|
      assert_not Account.new(valid_attributes(subdomain: bad)).valid?, "#{bad.inspect} should be invalid"
    end
  end

  test "rejects reserved subdomains" do
    %w[www app admin api login].each do |reserved|
      assert_not Account.new(valid_attributes(subdomain: reserved)).valid?, "#{reserved} should be reserved"
    end
  end

  test "subdomain is unique case-insensitively" do
    Account.create!(valid_attributes(subdomain: "acme"))
    assert_not Account.new(valid_attributes(name: "Other", subdomain: "ACME")).valid?
  end

  test "defaults to the free plan with empty ai_config" do
    account = Account.create!(valid_attributes)
    assert_equal "free", account.plan
    assert_equal({}, account.ai_config)
  end

  # The column stores a customer credential. Deliberately not shaped like a real vendor key.
  ACCOUNT_KEY_FIXTURE = "account-provisioned-key-fixture".freeze

  test "an account's AI key is unreadable in the column that stores it" do
    account = Account.create!(valid_attributes(ai_api_key: ACCOUNT_KEY_FIXTURE))
    stored = Account.connection.select_value(
      Account.sanitize_sql([ "SELECT ai_api_key FROM accounts WHERE id = ?", account.id ])
    )

    assert_not_equal ACCOUNT_KEY_FIXTURE, stored
    assert_no_match(/provisioned-key-fixture/, stored.to_s)
    assert_equal ACCOUNT_KEY_FIXTURE, account.reload.ai_api_key
  end

  test "an account with no key of its own stores nothing rather than an empty string" do
    assert_nil Account.create!(valid_attributes).ai_api_key
  end

  # Storing an id nothing serves would embed every document against a 400 and
  # settle the whole account failed, with the rebuild already under way.
  test "an account can only hold a model the app offers" do
    assert Account.new(valid_attributes(embedding_model: AI::EmbeddingModels.ids.first)).valid?
    assert_not Account.new(valid_attributes(embedding_model: "nobody/nothing")).valid?
  end

  # Nil is every account that predates the picker, and it means the adapter's pin
  # rather than an absent model. Requiring a value would invalidate all of them.
  test "an account that never picked one is still valid" do
    account = Account.create!(valid_attributes)

    assert_nil account.embedding_model
    assert account.valid?
  end

  # An unlisted stored model shouldn't fail validation on unrelated saves.
  test "an unlisted model already stored does not block an unrelated change" do
    account = Account.create!(valid_attributes)
    account.update_column(:embedding_model, "retired/model-1")

    account.name = "Acme Renamed"

    assert account.valid?, "only a change to the model itself is checked"
  end

  def embedded_document(account, filename: "vouchers.md")
    uploader = User.create!(email: "uploader-#{filename}@neutro.test", password: "password123")
    document = Actions::UploadDocument.call(account: account, uploaded_by: uploader, filename: filename,
                                            content: "# Vouchers\n\nExpiry is 30 days.")
    Actions::EmbedDocument.call(document: document)
  end

  # A failed rebuild keeps old chunks but status is failed, not pending.
  test "a document left on the previous model counts as awaiting rebuild" do
    account = Account.create!(valid_attributes)
    document = embedded_document(account)
    account.update!(embedding_model: AI::EmbeddingModels.ids.first)
    document.update!(status: :failed)

    assert_equal 1, account.documents_awaiting_rebuild
  end

  # `where.not` skips NULL rows, so it missed all pre-column chunks that needed rebuilding.
  test "a chunk written before the stamp existed counts as awaiting rebuild" do
    account = Account.create!(valid_attributes)
    embedded_document(account)
    account.update!(embedding_model: AI::EmbeddingModels.ids.first)
    account.document_chunks.update_all(embedding_model: nil)

    assert_equal 1, account.documents_awaiting_rebuild
  end

  test "a document rebuilt on the chosen model is not counted" do
    account = Account.create!(valid_attributes)
    document = embedded_document(account)
    account.update!(embedding_model: AI::EmbeddingModels.ids.first)
    document.chunks.update_all(embedding_model: AI::EmbeddingModels.ids.first)

    assert_equal 0, account.documents_awaiting_rebuild
  end

  # With no model chosen, nothing disagrees; comparing against the pin would report all as mid-rebuild.
  test "an account that never picked a model reports nothing awaiting" do
    account = Account.create!(valid_attributes)
    embedded_document(account)

    assert_equal 0, account.documents_awaiting_rebuild
  end

  test "a document still queued counts, even before it has chunks to disagree" do
    account = Account.create!(valid_attributes)
    document = embedded_document(account)
    account.update!(embedding_model: AI::EmbeddingModels.ids.first)
    document.chunks.update_all(embedding_model: AI::EmbeddingModels.ids.first)
    document.update!(status: :pending)

    assert_equal 1, account.documents_awaiting_rebuild
  end

  test "metered reads today's row for a daily metric and this month's for a monthly one" do
    account = Account.create!(valid_attributes)
    AccountMeter.record(account: account, metric: "questions", by: 3)
    AccountMeter.record(account: account, metric: "generation_tokens", by: 120)

    assert_equal 3, account.metered("questions")
    assert_equal 120, account.metered("generation_tokens")
  end

  # A period nothing was recorded in is zero, not nil. Every caller renders it.
  test "a metric never recorded reads as zero" do
    assert_equal 0, Account.create!(valid_attributes).metered("questions")
  end

  test "closing an account takes its chat messages with it" do
    account = Account.create!(valid_attributes)
    user = User.create!(email: "asker@neutro.test", password: "password123")
    Membership.create!(account: account, user: user, role: :owner)
    conversation = Conversation.open(account: account, user: user, question: "what expires?")
    ChatMessage.create!(conversation: conversation, account: account, user: user,
                        role: :question, content: "what expires?")

    assert_difference -> { ChatMessage.count }, -1 do
      account.destroy!
    end
  end

  # Restricting is a decision someone makes, so the shipped state has to be the
  # one nobody chose.
  test "an account starts active" do
    account = Account.create!(name: "Acme", subdomain: "acme")

    assert_predicate account, :active?
    assert_nil account.note
  end

  test "a status outside the two the app enforces is refused" do
    account = Account.new(name: "Acme", subdomain: "acme", status: "banned")

    assert_not account.valid?
    assert_includes account.errors[:status], "is not a status this app has"
  end

  test "every account may answer on the models this app measured" do
    account = Account.create!(valid_attributes)

    assert_equal AI::GenerationModels.ids, account.available_generation_models.map(&:id)
    assert account.may_use_generation_model?(AI::GenerationModels.ids.first)
  end

  test "an account with a key of its own may answer on a model it named" do
    account = Account.create!(valid_attributes(ai_api_key: ACCOUNT_KEY_FIXTURE,
                                               ai_config: { "generation_models" => [ "anthropic/claude-sonnet-4" ] }))

    assert account.may_use_generation_model?("anthropic/claude-sonnet-4")
    assert_includes account.available_generation_models.map(&:id), "anthropic/claude-sonnet-4"
  end

  # A named model without a key runs on the deployment's key and goes uncounted.
  test "a named model is refused while the account has no key of its own" do
    account = Account.create!(valid_attributes(ai_config: { "generation_models" => [ "anthropic/claude-sonnet-4" ] }))

    assert_not account.may_use_generation_model?("anthropic/claude-sonnet-4")
    assert_equal AI::GenerationModels.ids, account.available_generation_models.map(&:id)
  end

  test "one organization's named model is not another's to use" do
    Account.create!(valid_attributes(ai_api_key: ACCOUNT_KEY_FIXTURE,
                                     ai_config: { "generation_models" => [ "anthropic/claude-sonnet-4" ] }))
    other = Account.create!(valid_attributes(name: "Globex", subdomain: "globex", ai_api_key: ACCOUNT_KEY_FIXTURE))

    assert_not other.may_use_generation_model?("anthropic/claude-sonnet-4")
  end

  test "naming a model this app already lists does not offer it twice" do
    listed = AI::GenerationModels.ids.first
    account = Account.create!(valid_attributes(ai_api_key: ACCOUNT_KEY_FIXTURE,
                                               ai_config: { "generation_models" => [ listed, "x/y", "x/y" ] }))

    ids = account.available_generation_models.map(&:id)

    assert_equal ids.uniq, ids
    assert_equal AI::GenerationModels.ids + [ "x/y" ], ids
  end

  # Nothing measured it, so the composer has no score to show and must not imply one.
  test "a named model carries no golden-set score" do
    account = Account.create!(valid_attributes(ai_api_key: ACCOUNT_KEY_FIXTURE,
                                               ai_config: { "generation_models" => [ "anthropic/claude-sonnet-4" ] }))

    named = account.available_generation_models.last

    assert_equal "anthropic/claude-sonnet-4", named.label
    assert_not_predicate named, :measured?
    assert_predicate AI::GenerationModels.all.first, :measured?
  end
end
