class AddProcessingFieldsToNotes < ActiveRecord::Migration[8.1]
  def change
    add_column :notes, :summary, :text
    add_column :notes, :tags, :string, array: true, default: []
    add_column :notes, :status, :integer, default: 0, null: false
    add_index :notes, :status
  end
end
