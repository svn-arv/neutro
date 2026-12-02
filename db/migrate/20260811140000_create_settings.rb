class CreateSettings < ActiveRecord::Migration[8.1]
  def change
    # Deployment-wide settings that have to change without a deploy. Not tenant
    # config: an account pins its own vendor in ai_config, and that still wins.
    create_table :settings do |t|
      t.string :var, null: false
      t.text :value
      t.timestamps
    end

    add_index :settings, :var, unique: true
  end
end
