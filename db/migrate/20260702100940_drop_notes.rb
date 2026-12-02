class DropNotes < ActiveRecord::Migration[8.1]
  def change
    drop_table :notes do |t|
      t.text "body"
      t.datetime "created_at", null: false
      t.integer "status", default: 0, null: false
      t.text "summary"
      t.string "tags", default: [], array: true
      t.string "title"
      t.datetime "updated_at", null: false
      t.bigint "user_id", null: false
      t.index [ "status" ], name: "index_notes_on_status"
      t.index [ "user_id" ], name: "index_notes_on_user_id"
    end
  end
end
