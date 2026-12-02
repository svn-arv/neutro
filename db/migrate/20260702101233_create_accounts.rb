class CreateAccounts < ActiveRecord::Migration[8.1]
  def change
    create_table :accounts do |t|
      t.string :name, null: false
      t.string :subdomain, null: false
      t.string :plan, null: false, default: "free"
      t.jsonb :ai_config, null: false, default: {}

      t.timestamps
    end
    add_index :accounts, :subdomain, unique: true
  end
end
