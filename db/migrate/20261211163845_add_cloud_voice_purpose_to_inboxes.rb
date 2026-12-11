class AddCloudVoicePurposeToInboxes < ActiveRecord::Migration[8.0]
  def change
    add_column :inboxes, :cloud_voice_purpose, :string
  end
end
