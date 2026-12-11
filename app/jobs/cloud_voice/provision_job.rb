class CloudVoice::ProvisionJob < ApplicationJob
  queue_as :low

  UNAVAILABLE = %i[disabled restricted inactive ineligible wrong_callback unsubscribed].freeze

  def perform(inbox_id)
    return unless CloudVoice.auto_enable?

    inbox = Inbox.find_by(id: inbox_id, channel_type: 'Channel::Whatsapp')
    return unless inbox&.channel

    status = CloudVoice::Provision.new(inbox).perform
    inbox.update!(cloud_voice_phone_id: nil) if UNAVAILABLE.include?(status) && inbox.cloud_voice_phone_id.present?
    status
  rescue CloudVoice::ProviderError, CloudVoice::Invalid => e
    # The next health check retries. Never log provider payloads or credentials.
    Rails.logger.warn("WhatsApp calling setup failed inbox=#{inbox_id} code=#{e.message.to_i}")
    :unavailable
  end
end
