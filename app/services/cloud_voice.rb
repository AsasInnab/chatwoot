module CloudVoice
  class Conflict < StandardError; end
  class Invalid < StandardError; end
  class ProviderError < StandardError; end

  def self.inbox_ids
    ENV.fetch('CLOUD_VOICE_INBOX_IDS', '').split(',').map { |id| Integer(id.strip, 10) }
  end

  def self.auto_enable?
    ENV['CLOUD_VOICE_AUTO_ENABLE'] == 'true'
  end

  def self.supported?(inbox)
    inbox&.whatsapp? && inbox.channel&.voice_calling_supported? && !inbox.channel.voice_enabled?
  end

  def self.enabled?(inbox)
    return false unless inbox
    return supported?(inbox) if inbox_ids.include?(inbox.id)
    return false unless auto_enable? && inbox.cloud_voice_phone_id.present? && supported?(inbox)

    inbox.cloud_voice_phone_id == inbox.channel.provider_config['phone_number_id'].to_s
  end

  def self.default_purpose
    ENV['CLOUD_VOICE_PURPOSE'].to_s.strip.presence
  end

  def self.purpose(inbox)
    inbox.cloud_voice_purpose || default_purpose
  end

  def self.language
    ENV.fetch('CLOUD_VOICE_LANGUAGE', 'en_US')
  end

  def self.capture(inbox)
    purpose = self.purpose(inbox)
    raise Invalid unless purpose && purpose.length.between?(1, 250)

    { status: 'ENABLED', purpose: purpose, announcement_language: language }
  end

  def self.options(inbox)
    { ice_servers: JSON.parse(ENV.fetch('CLOUD_VOICE_ICE_SERVERS', '[]')), purpose: purpose(inbox) }
  end
end
