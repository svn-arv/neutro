class CreateAccountFreeModelRequests < ActiveRecord::Migration[8.1]
  # Not columns on account_usages: that period is a month, this one a day, and on
  # the first of any month they resolve to the same period_start.
  def change
    create_table :account_free_model_requests do |t|
      t.references :account, null: false, foreign_key: true
      t.date :period_start, null: false
      t.integer :requests, null: false, default: 0

      t.timestamps
    end

    add_index :account_free_model_requests, [ :account_id, :period_start ], unique: true
  end
end
