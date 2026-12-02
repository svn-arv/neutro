class AddOmniauthToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :provider, :string
    add_column :users, :uid, :string
    # One Google identity is one user. Without this a duplicated uid would let
    # two rows answer the same sign-in and which one wins is arbitrary.
    add_index :users, %i[provider uid], unique: true
  end
end
