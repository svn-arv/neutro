# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_08_24_100000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "vector"

  create_table "account_meters", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.string "metric", null: false
    t.string "period", null: false
    t.date "period_start", null: false
    t.datetime "updated_at", null: false
    t.bigint "value", default: 0, null: false
    t.index ["account_id", "metric", "period_start"], name: "index_account_meters_on_account_id_and_metric_and_period_start", unique: true
    t.index ["account_id"], name: "index_account_meters_on_account_id"
  end

  create_table "accounts", force: :cascade do |t|
    t.text "ai_api_key"
    t.jsonb "ai_config", default: {}, null: false
    t.datetime "created_at", null: false
    t.string "embedding_model"
    t.string "name", null: false
    t.text "note"
    t.string "plan", default: "free", null: false
    t.string "status", default: "active", null: false
    t.string "subdomain", null: false
    t.datetime "updated_at", null: false
    t.index ["subdomain"], name: "index_accounts_on_subdomain", unique: true
  end

  create_table "chat_messages", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.text "content"
    t.bigint "conversation_id", null: false
    t.datetime "created_at", null: false
    t.bigint "query_id"
    t.string "role", null: false
    t.jsonb "sources", default: [], null: false
    t.string "status"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["account_id"], name: "index_chat_messages_on_account_id"
    t.index ["conversation_id", "created_at"], name: "index_chat_messages_on_conversation_id_and_created_at"
    t.index ["conversation_id"], name: "index_one_pending_answer_per_conversation", unique: true, where: "((status)::text = 'pending'::text)"
    t.index ["query_id"], name: "index_chat_messages_on_query_id"
    t.index ["user_id"], name: "index_chat_messages_on_user_id"
  end

  create_table "conversations", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.string "generation_model"
    t.datetime "last_message_at", null: false
    t.string "title"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["account_id", "user_id", "last_message_at"], name: "idx_on_account_id_user_id_last_message_at_ea5573cc4a"
    t.index ["account_id"], name: "index_conversations_on_account_id"
    t.index ["user_id"], name: "index_conversations_on_user_id"
  end

  create_table "document_chunks", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.text "content", null: false
    t.virtual "content_search", type: :tsvector, as: "to_tsvector('english'::regconfig, content)", stored: true
    t.datetime "created_at", null: false
    t.bigint "document_id", null: false
    t.integer "document_version", null: false
    t.vector "embedding", limit: 1024, null: false
    t.string "embedding_model"
    t.string "heading_path", default: "", null: false
    t.integer "position", null: false
    t.integer "token_count", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "embedding_model"], name: "index_document_chunks_on_account_id_and_embedding_model"
    t.index ["account_id"], name: "index_document_chunks_on_account_id"
    t.index ["content_search"], name: "index_document_chunks_on_content_search", using: :gin
    t.index ["document_id", "position"], name: "index_document_chunks_on_document_id_and_position"
    t.index ["document_id"], name: "index_document_chunks_on_document_id"
    t.index ["embedding"], name: "index_document_chunks_on_embedding", opclass: :vector_cosine_ops, using: :hnsw
  end

  create_table "documents", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.text "body", null: false
    t.string "checksum", null: false
    t.datetime "content_updated_at", default: -> { "CURRENT_TIMESTAMP" }, null: false
    t.datetime "created_at", null: false
    t.string "source_filename", null: false
    t.string "status", default: "pending", null: false
    t.bigint "team_id"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.bigint "uploaded_by_id", null: false
    t.integer "version", default: 1, null: false
    t.index ["account_id", "source_filename"], name: "index_documents_on_account_id_and_source_filename", unique: true
    t.index ["account_id", "status"], name: "index_documents_on_account_id_and_status"
    t.index ["account_id"], name: "index_documents_on_account_id"
    t.index ["team_id"], name: "index_documents_on_team_id"
    t.index ["uploaded_by_id"], name: "index_documents_on_uploaded_by_id"
  end

  create_table "drive_connections", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "connected_by_id", null: false
    t.datetime "created_at", null: false
    t.string "folder_id", null: false
    t.string "folder_name", null: false
    t.text "refresh_token", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_drive_connections_on_account_id", unique: true
    t.index ["connected_by_id"], name: "index_drive_connections_on_connected_by_id"
  end

  create_table "invitations", force: :cascade do |t|
    t.datetime "accepted_at"
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.bigint "invited_by_id", null: false
    t.string "role", default: "member", null: false
    t.string "token", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_invitations_on_account_id"
    t.index ["invited_by_id"], name: "index_invitations_on_invited_by_id"
    t.index ["token"], name: "index_invitations_on_token", unique: true
  end

  create_table "memberships", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.string "role", default: "member", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["account_id"], name: "index_memberships_on_account_id"
    t.index ["user_id", "account_id"], name: "index_memberships_on_user_id_and_account_id", unique: true
    t.index ["user_id"], name: "index_memberships_on_user_id"
  end

  create_table "queries", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.boolean "answered", null: false
    t.datetime "created_at", null: false
    t.boolean "helpful"
    t.text "question", null: false
    t.float "retrieval_confidence"
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["account_id", "created_at"], name: "index_queries_on_account_id_and_created_at"
    t.index ["user_id"], name: "index_queries_on_user_id"
  end

  create_table "settings", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "value"
    t.string "var", null: false
    t.index ["var"], name: "index_settings_on_var", unique: true
  end

  create_table "team_memberships", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "team_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["team_id"], name: "index_team_memberships_on_team_id"
    t.index ["user_id", "team_id"], name: "index_team_memberships_on_user_id_and_team_id", unique: true
    t.index ["user_id"], name: "index_team_memberships_on_user_id"
  end

  create_table "teams", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "name"], name: "index_teams_on_account_id_and_name", unique: true
    t.index ["account_id"], name: "index_teams_on_account_id"
  end

  create_table "users", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "provider"
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.string "uid"
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["provider", "uid"], name: "index_users_on_provider_and_uid", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  add_foreign_key "account_meters", "accounts"
  add_foreign_key "chat_messages", "accounts"
  add_foreign_key "chat_messages", "conversations"
  add_foreign_key "chat_messages", "queries", on_delete: :nullify
  add_foreign_key "chat_messages", "users"
  add_foreign_key "conversations", "accounts"
  add_foreign_key "conversations", "users"
  add_foreign_key "document_chunks", "accounts"
  add_foreign_key "document_chunks", "documents"
  add_foreign_key "documents", "accounts"
  add_foreign_key "documents", "teams", on_delete: :nullify
  add_foreign_key "documents", "users", column: "uploaded_by_id"
  add_foreign_key "drive_connections", "accounts"
  add_foreign_key "drive_connections", "users", column: "connected_by_id"
  add_foreign_key "invitations", "accounts"
  add_foreign_key "invitations", "users", column: "invited_by_id"
  add_foreign_key "memberships", "accounts"
  add_foreign_key "memberships", "users"
  add_foreign_key "queries", "accounts"
  add_foreign_key "queries", "users", on_delete: :nullify
  add_foreign_key "team_memberships", "teams"
  add_foreign_key "team_memberships", "users"
  add_foreign_key "teams", "accounts"
end
