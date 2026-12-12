class AddMeetingTypeToConversationMeetings < ActiveRecord::Migration[8.0]
  def change
    add_column :conversation_meetings, :meeting_type, :string, default: 'google_meet', null: false
  end
end
