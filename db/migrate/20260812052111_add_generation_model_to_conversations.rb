class AddGenerationModelToConversations < ActiveRecord::Migration[8.1]
  def change
    add_column :conversations, :generation_model, :string
  end
end
