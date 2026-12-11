module CloudVoice
  class Conflict < StandardError; end
  class Invalid < StandardError; end
  class ProviderError < StandardError; end

  def self.inbox_ids
    ENV.fetch('CLOUD_VOICE_INBOX_IDS', '').split(',').map { |id| Integer(id.strip, 10) }
  end

  def self.enabled?(inbox)
    inbox_ids.include?(inbox.id) && inbox.whatsapp? && inbox.channel.voice_calling_supported? && !inbox.channel.voice_enabled?
  end

  def self.capture
    purpose = ENV['CLOUD_VOICE_PURPOSE'].to_s.strip
    raise Invalid unless purpose.length.between?(1, 250)

    { status: 'ENABLED', purpose: purpose, announcement_language: ENV.fetch('CLOUD_VOICE_LANGUAGE', 'en_US') }
  end

  def self.options
    { ice_servers: JSON.parse(ENV.fetch('CLOUD_VOICE_ICE_SERVERS', '[]')), purpose: ENV['CLOUD_VOICE_PURPOSE'].presence }
  end
end
