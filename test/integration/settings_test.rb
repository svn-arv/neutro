require "test_helper"

class SettingsTest < ActionDispatch::IntegrationTest
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @owner = User.create!(email: "owner@neutro.test", password: "password123")
    Membership.create!(user: @owner, account: @account, role: :owner)
    @document = Actions::UploadDocument.call(account: @account, uploaded_by: @owner,
                                             filename: "vouchers.md",
                                             content: "# Vouchers\n\nExpiry is 30 days.")
    Actions::EmbedDocument.call(document: @document)
    @model = AI::EmbeddingModels.ids.first
    sign_in @owner
    host! "acme.example.com"
  end

  test "the search model in use is named, with the score that qualified it" do
    get settings_path

    assert_response :success
    assert_match AI::EmbeddingModels.default.label, @response.body
    assert_match "19 of 19", @response.body
  end

  # The switch is confirmed to warn that rebuilds degrade answers and take time.
  test "the page says the rebuild takes time and degrades answers while it runs" do
    get settings_path

    assert_match(/incomplete|degraded|may not find/i, @response.body)
    assert_match(/rebuild/i, @response.body)
  end

  test "choosing a model queues the rebuild and keeps the choice" do
    assert_enqueued_jobs 1, only: EmbedDocumentJob do
      patch settings_path, params: { account: { embedding_model: @model } }
    end

    assert_redirected_to documents_path
    assert_equal @model, @account.reload.embedding_model
  end

  # Unlisted models are refused to avoid embedding against a 400 after marking
  # documents pending.
  test "a model that is not offered is refused rather than stored" do
    assert_no_enqueued_jobs only: EmbedDocumentJob do
      patch settings_path, params: { account: { embedding_model: "nobody/nothing" } }
    end

    assert_nil @account.reload.embedding_model
  end

  # Rebuilds degrade search for the whole organization, so members must not
  # trigger them.
  test "a member cannot rebuild the organization's search" do
    member = User.create!(email: "member@neutro.test", password: "password123")
    Membership.create!(user: member, account: @account, role: :member)
    sign_in member

    assert_no_enqueued_jobs only: EmbedDocumentJob do
      patch settings_path, params: { account: { embedding_model: @model } }
    end

    assert_nil @account.reload.embedding_model
  end

  test "a member is not shown a control they cannot use" do
    member = User.create!(email: "member@neutro.test", password: "password123")
    Membership.create!(user: member, account: @account, role: :member)
    sign_in member

    get settings_path

    assert_response :success
    assert_no_match(/<select/, @response.body)
  end

  # Chunks are stamped with their model. A partial rebuild (chunks under two
  # models) is reported, not left silent where search could answer from both.
  test "documents left on the previous model are reported, not left to be noticed" do
    Actions::ReembedKnowledge.call(account: @account, model: @model)

    get settings_path

    assert_match(/1 of 1/, @response.body)
  end

  # Only accounts with their own upstream key see the naming control. Absent is
  # better than disabled so it doesn't read as a missing feature.
  test "naming your own answering model is offered once the organization has its own key" do
    get settings_path
    assert_no_match(/generation_models/, @response.body)

    @account.update!(ai_api_key: "account-provisioned-key-fixture")
    get settings_path

    assert_match(/generation_models/, @response.body)
  end

  test "a named model is stored and offered to the composer" do
    @account.update!(ai_api_key: "account-provisioned-key-fixture")

    patch settings_models_path, params: { account: { generation_models: "anthropic/claude-sonnet-4\nopenai/gpt-5" } }

    assert_redirected_to settings_path
    assert_equal [ "anthropic/claude-sonnet-4", "openai/gpt-5" ], @account.reload.custom_generation_model_ids
  end

  test "blank lines and stray spacing do not become models" do
    @account.update!(ai_api_key: "account-provisioned-key-fixture")

    patch settings_models_path, params: { account: { generation_models: "  anthropic/claude-sonnet-4  \n\n\n" } }

    assert_equal [ "anthropic/claude-sonnet-4" ], @account.reload.custom_generation_model_ids
  end

  # Empty textarea must clear models, not be ignored, as it's the removal mechanism.
  test "emptying the box removes the models rather than being ignored" do
    @account.update!(ai_api_key: "account-provisioned-key-fixture",
                     ai_config: { "generation_models" => [ "anthropic/claude-sonnet-4" ] })

    patch settings_models_path, params: { account: { generation_models: "" } }

    assert_empty @account.reload.custom_generation_model_ids
  end

  # Requests without the textarea field are distinct from clearing it, yet
  # structurally identical. The form always sends the box to preserve intent.
  test "a request that names no box leaves the models alone" do
    @account.update!(ai_api_key: "account-provisioned-key-fixture",
                     ai_config: { "generation_models" => [ "anthropic/claude-sonnet-4" ] })

    patch settings_models_path

    assert_equal [ "anthropic/claude-sonnet-4" ], @account.reload.custom_generation_model_ids
  end

  test "a line that cannot be a model id is dropped rather than stored" do
    @account.update!(ai_api_key: "account-provisioned-key-fixture")

    patch settings_models_path,
          params: { account: { generation_models: "anthropic/claude-sonnet-4\nnot a model id\n#{'x' * 200}" } }

    assert_equal [ "anthropic/claude-sonnet-4" ], @account.reload.custom_generation_model_ids
  end

  test "a member sees which models the organization named without a box to change them" do
    @account.update!(ai_api_key: "account-provisioned-key-fixture",
                     ai_config: { "generation_models" => [ "anthropic/claude-sonnet-4" ] })
    member = User.create!(email: "member@neutro.test", password: "password123")
    Membership.create!(user: member, account: @account, role: :member)
    sign_in member

    get settings_path

    assert_match "anthropic/claude-sonnet-4", @response.body
    assert_no_match(/<textarea/, @response.body)
  end

  test "naming a model is refused for an account on the shared key" do
    patch settings_models_path, params: { account: { generation_models: "anthropic/claude-sonnet-4" } }

    assert_empty @account.reload.custom_generation_model_ids
  end

  test "a member cannot name the organization's models" do
    @account.update!(ai_api_key: "account-provisioned-key-fixture")
    member = User.create!(email: "member@neutro.test", password: "password123")
    Membership.create!(user: member, account: @account, role: :member)
    sign_in member

    patch settings_models_path, params: { account: { generation_models: "anthropic/claude-sonnet-4" } }

    assert_empty @account.reload.custom_generation_model_ids
  end

  test "an organization's named models are not reachable from another's subdomain" do
    @account.update!(ai_api_key: "account-provisioned-key-fixture")
    Account.create!(name: "Globex", subdomain: "globex")
    host! "globex.example.com"

    patch settings_models_path, params: { account: { generation_models: "anthropic/claude-sonnet-4" } }

    assert_empty @account.reload.custom_generation_model_ids
  end

  test "an organization's model is not reachable from another's subdomain" do
    Account.create!(name: "Globex", subdomain: "globex")
    host! "globex.example.com"

    patch settings_path, params: { account: { embedding_model: @model } }

    assert_nil @account.reload.embedding_model
  end
end
