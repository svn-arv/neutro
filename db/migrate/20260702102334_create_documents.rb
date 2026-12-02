class CreateDocuments < ActiveRecord::Migration[8.1]
  def change
    create_table :documents do |t|
      t.references :account, null: false, foreign_key: true
      t.references :uploaded_by, null: false, foreign_key: { to_table: :users }
      t.string :title, null: false
      t.string :source_filename, null: false
      t.text :body, null: false
      t.string :status, null: false, default: "pending"
      t.string :checksum, null: false
      t.integer :version, null: false, default: 1

      t.timestamps
    end
    add_index :documents, %i[account_id source_filename], unique: true
    add_index :documents, %i[account_id status]
  end
end
