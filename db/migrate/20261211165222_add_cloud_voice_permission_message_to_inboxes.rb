class AddCloudVoicePermissionMessageToInboxes < ActiveRecord::Migration[8.0]
  def change
    add_column :inboxes, :cloud_voice_permission_message, :text
  end
end
