class CreateDriveConnections < ActiveRecord::Migration[8.1]
  def change
    create_table :drive_connections do |t|
      t.references :account, null: false, foreign_key: true, index: { unique: true }
      t.references :connected_by, null: false, foreign_key: { to_table: :users }
      t.text :refresh_token, null: false
      t.string :folder_id, null: false
      t.string :folder_name, null: false

      t.timestamps
    end
  end
end
