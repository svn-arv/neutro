class CreateQueries < ActiveRecord::Migration[8.1]
  def change
    create_table :queries do |t|
      # index: false because every read is scoped to an account and ordered by
      # time, so the composite below covers it and a second index on account_id
      # alone would only cost writes.
      t.references :account, null: false, foreign_key: true, index: false

      # Nulled on delete rather than cascaded. This table exists apart from
      # chat_messages so that the record of an unanswered question survives its
      # thread being deleted and its asker leaving; cascading here would hand
      # back exactly what the separation bought.
      t.references :user, null: true, foreign_key: { on_delete: :nullify }

      t.text :question, null: false

      # Cosine distance of the nearest chunk. Null when retrieval matched nothing
      # at all, which is a gap rather than an error. Nothing else in the schema
      # keeps it, and with it kept, what any CONFIDENCE_DISTANCE_CEILING would
      # have done is answerable after the fact against real traffic.
      t.float :retrieval_confidence

      t.boolean :answered, null: false

      t.timestamps
    end

    add_index :queries, [ :account_id, :created_at ]
  end
end
