class CreateConversationMeetings < ActiveRecord::Migration[8.0]
  def change
    create_table :meeting_calendars do |t|
      t.references :account, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.text :encrypted_grant, null: false
      t.string :calendar_email, null: false
      t.string :host_email
      t.timestamps
    end

    create_table :conversation_meetings do |t|
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }
      t.string :request_key, null: false
      t.string :calendar_email, null: false
      t.string :host_email, null: false
      t.string :guest_email
      t.string :title, null: false
      t.datetime :starts_at, null: false
      t.integer :duration, null: false
      t.text :description, null: false, default: ''
      t.string :status, null: false, default: 'pending'
      t.string :meet_url
      t.bigint :message_id
      t.text :transcript
      t.timestamps
      t.index [:conversation_id, :request_key], unique: true
    end
  end
end
