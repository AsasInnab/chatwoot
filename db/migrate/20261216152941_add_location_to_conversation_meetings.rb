class AddLocationToConversationMeetings < ActiveRecord::Migration[8.0]
  def change
    add_column :conversation_meetings, :location, :text
  end
end
