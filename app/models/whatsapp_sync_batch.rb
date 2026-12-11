class WhatsappSyncBatch < ApplicationRecord
  belongs_to :inbox
  FIELDS = %w[history smb_app_state_sync].freeze

  def self.inbox_ids
    ENV.fetch('WHATSAPP_SYNC_INBOX_IDS', '').split(',').map { |id| Integer(id, 10) }
  end

  def self.enabled_on_waba?(waba_id)
    return false if inbox_ids.empty?

    Inbox.where(id: inbox_ids, channel_type: 'Channel::Whatsapp').includes(:channel).any? do |inbox|
      inbox.channel.provider_config['business_account_id'].to_s == waba_id.to_s
    end
  end

  # Preserve regular messages and calls in a mixed delivery. Never pass history
  # into the live message pipeline, even for a number outside our allowlist.
  def self.capture(payload, &verify)
    payload.fetch(:entry).flat_map do |entry|
      entry.fetch(:changes).filter_map do |change|
        unless FIELDS.include?(change[:field])
          next payload.merge(entry: [entry.merge(changes: [change])])
        end

        record_change(entry[:id], change, &verify)
        nil
      end
    end
  end

  def self.record_change(waba, change)
    metadata = change.dig(:value, :metadata)
    return if metadata.blank? || waba.blank?

    channel = Whatsapp::WebhookChannelFinderService.new(display_phone_number: metadata[:display_phone_number],
                                                       phone_number_id: metadata[:phone_number_id]).perform
    return unless channel && inbox_ids.include?(channel.inbox&.id) && channel.account.active?
    return unless channel.provider == 'whatsapp_cloud' && channel.provider_config['business_account_id'].to_s == waba.to_s

    yield channel
    data = { waba: waba, value: change.fetch(:value) }
    fingerprint = Digest::SHA256.hexdigest([change[:field], data].to_json)
    batch = find_or_create_by!(inbox_id: channel.inbox.id, fingerprint: fingerprint) do |row|
      row.field = change[:field]
      row.payload = data
    end
    WhatsappSyncJob.perform_later(batch.id) unless batch.completed_at
  end

  def current_channel?
    return false unless self.class.inbox_ids.include?(inbox_id) && inbox.whatsapp? && inbox.account.active?

    config = inbox.channel.provider_config
    config['business_account_id'].to_s == payload['waba'].to_s &&
      config['phone_number_id'].to_s == payload.dig('value', 'metadata', 'phone_number_id').to_s
  end
end
