class AddInvitationTokenToConversationMeetings < ActiveRecord::Migration[8.0]
  def change
    add_column :conversation_meetings, :invitation_token, :uuid, default: -> { 'gen_random_uuid()' }, null: false
    add_index :conversation_meetings, :invitation_token, unique: true
  end
end
