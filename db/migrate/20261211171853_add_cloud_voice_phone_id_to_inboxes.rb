class AddCloudVoicePhoneIdToInboxes < ActiveRecord::Migration[8.0]
  def change
    add_column :inboxes, :cloud_voice_phone_id, :string
  end
end
