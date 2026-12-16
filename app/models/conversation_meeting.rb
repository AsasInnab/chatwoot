class ConversationMeeting < ApplicationRecord
  REMINDER_MINUTES = 15

  belongs_to :conversation
  normalizes :location, with: ->(value) { value.strip.presence }

  validates :meeting_type, inclusion: { in: %w[google_meet whatsapp in_person] }
  validates :location, presence: true, length: { maximum: 500 }, if: :in_person?
  validates :location, absence: true, if: -> { google_meet? || whatsapp? }
  validates :description, length: { maximum: 4000 }
  validates :title, presence: true, length: { maximum: 160 }
  validates :request_key, format: { with: /\A[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/i }
  validates :guest_email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true
  validates :duration, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 1440 }
  validates :starts_at, presence: true
  validates :transcript, length: { maximum: 250_000 }, allow_nil: true
  validate :future_time, if: -> { new_record? || will_save_change_to_starts_at? }

  def whatsapp?
    meeting_type == 'whatsapp'
  end

  def in_person?
    meeting_type == 'in_person'
  end

  def google_meet?
    meeting_type == 'google_meet'
  end

  def calendar_location
    return 'WhatsApp call' if whatsapp?
    return location if in_person?

    meet_url
  end

  def ends_at
    starts_at + duration.minutes
  end

  def shareable?
    status == 'scheduled' && ends_at.future? && calendar_location.present?
  end

  def event_id
    Digest::SHA256.hexdigest("cw-meet/#{conversation.account_id}/#{conversation_id}/#{request_key}")
  end

  def card
    slice(:id, :meeting_type, :location, :title, :guest_email, :host_email, :starts_at, :duration, :description, :status, :meet_url)
      .merge(has_transcript: transcript.present?)
  end

  def publish_card!
    attrs = { content: title, additional_attributes: { 'scheduled_meeting' => card } }
    if message_id && (message = conversation.messages.find_by(id: message_id, private: true))
      message.update!(attrs)
    else
      message = conversation.messages.create!(attrs.merge(account_id: conversation.account_id, inbox_id: conversation.inbox_id,
                                                          source_id: "meeting/#{id}", message_type: :outgoing, private: true, sender: Current.user))
      update!(message_id: message.id)
    end
  end

  private

  def future_time
    errors.add(:starts_at, :invalid) if starts_at && starts_at <= Time.current
  end
end
