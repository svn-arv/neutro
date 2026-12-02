class AddStatusAndNoteToAccounts < ActiveRecord::Migration[8.1]
  def change
    # Two states, because only one of them does anything: restricted blocks
    # asking. A third value would be a state nothing enforces.
    add_column :accounts, :status, :string, null: false, default: "active"
    # Written for whoever restricted the account, and shown only in the
    # deployment usage report. Never rendered to the tenant.
    add_column :accounts, :note, :text
  end
end
