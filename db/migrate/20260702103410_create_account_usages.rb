class CreateAccountUsages < ActiveRecord::Migration[8.1]
  def change
    create_table :account_usages do |t|
      t.references :account, null: false, foreign_key: true
      t.date :period_start, null: false
      t.bigint :embedding_tokens, null: false, default: 0
      t.bigint :generation_tokens, null: false, default: 0

      t.timestamps
    end
    add_index :account_usages, %i[account_id period_start], unique: true
  end
end
