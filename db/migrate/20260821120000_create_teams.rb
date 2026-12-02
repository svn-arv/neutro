class CreateTeams < ActiveRecord::Migration[8.1]
  def change
    create_table :teams do |t|
      t.references :account, null: false, foreign_key: true
      t.string :name, null: false

      t.timestamps
    end
    add_index :teams, %i[account_id name], unique: true

    create_table :team_memberships do |t|
      t.references :user, null: false, foreign_key: true
      t.references :team, null: false, foreign_key: true

      t.timestamps
    end
    add_index :team_memberships, %i[user_id team_id], unique: true

    # Who owns the document, not who may read it: every document stays searchable
    # org-wide, so nullify on delete leaves the knowledge and drops only the label.
    add_reference :documents, :team, foreign_key: { on_delete: :nullify }
  end
end
