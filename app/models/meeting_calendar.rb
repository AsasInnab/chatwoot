class MeetingCalendar < ApplicationRecord
  belongs_to :account
  validates :calendar_email, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :host_email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true

  def refresh_token=(value)
    self.encrypted_grant = self.class.cipher.encrypt_and_sign(value, purpose: "account/#{account_id}")
  end

  def refresh_token
    self.class.cipher.decrypt_and_verify(encrypted_grant, purpose: "account/#{account_id}")
  end

  def self.cipher
    key = Rails.application.key_generator.generate_key('meeting calendar credentials v1', 32)
    ActiveSupport::MessageEncryptor.new(key, cipher: 'aes-256-gcm')
  end
end
