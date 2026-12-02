class CreateAccountMeters < ActiveRecord::Migration[8.1]
  def up
    create_table :account_meters do |t|
      t.references :account, null: false, foreign_key: true
      t.string :metric, null: false
      t.string :period, null: false
      t.date :period_start, null: false
      t.bigint :value, null: false, default: 0

      t.timestamps
    end
    add_index :account_meters, %i[account_id metric period_start], unique: true

    execute <<~SQL.squish
      INSERT INTO account_meters (account_id, metric, period, period_start, value, created_at, updated_at)
      SELECT account_id, 'embedding_tokens', 'month', period_start, embedding_tokens, created_at, updated_at
      FROM account_usages WHERE embedding_tokens > 0
      UNION ALL
      SELECT account_id, 'generation_tokens', 'month', period_start, generation_tokens, created_at, updated_at
      FROM account_usages WHERE generation_tokens > 0
      UNION ALL
      SELECT account_id, 'questions', 'day', period_start, requests, created_at, updated_at
      FROM account_free_model_requests WHERE requests > 0
    SQL

    drop_table :account_usages
    drop_table :account_free_model_requests
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
