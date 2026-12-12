class CloudVoice::Webhook
  # Resolve and verify every destination before enqueuing any work from a batch.
  def dispatch(payload)
    entries = Array(payload[:entry]).flat_map do |entry|
      Array(entry[:changes]).map do |change|
        channel = resolve(entry[:id], change[:value])
        yield channel if channel
        [entry, change, channel]
      end
    end

    entries.filter_map do |entry, change, channel|
      next if change[:field] == 'tracking_events'

      if channel && change[:field] == 'calls'
        process(channel.inbox.id, change[:value]) if channel.account.active?
        next
      end

      permission_reply(change[:value]) if channel
      payload.merge(entry: [entry.merge(changes: [change])])
    end
  end

  private

  def resolve(waba, value)
    metadata = value[:metadata] || {}
    channel = Whatsapp::WebhookChannelFinderService.new(
      display_phone_number: metadata[:display_phone_number], phone_number_id: metadata[:phone_number_id]
    ).perform
    return unless channel && CloudVoice.enabled?(channel.inbox)

    raise CloudVoice::Invalid unless waba.present? && waba.to_s == channel.provider_config['business_account_id'].to_s

    channel
  end

  def permission_reply(value)
    message = value.dig(:messages, 0)
    reply = message&.dig(:interactive, :call_permission_reply, :response)
    return unless %w[accept reject].include?(reply)

    # Keep the message id and context for Chatwoot's normal deduplication and reply threading.
    message[:cloud_voice_permission] = reply
    message.delete(:interactive)
    message[:type] = 'text'
    message[:text] = { body: I18n.t(reply == 'accept' ? 'cloud_voice.approved' : 'cloud_voice.denied') }
  end

  def process(inbox_id, value)
    Array(value[:calls]).each do |event|
      case event[:event]
      when 'call_recording_available'
        archive(inbox_id, event, 'audio', event.dig(:call_recording, :audio))
      when 'call_transcript_available', 'call_transcription_available'
        archive(inbox_id, event, 'transcript', event.dig(:call_transcript, :document))
      when 'connect', 'terminate'
        contact = Array(value[:contacts]).find { |item| item[:wa_id].present? && item[:wa_id] == event[:from] }
        CloudVoice::EventJob.perform_later(inbox_id, event, contact)
      end
    end
    Array(value[:statuses]).each do |status|
      CloudVoice::EventJob.perform_later(inbox_id, status) if %w[ACCEPTED REJECTED].include?(status[:status])
    end
  end

  def archive(inbox_id, event, kind, media)
    CloudVoice::ArchiveJob.perform_later(inbox_id, event.fetch(:id), kind, media.fetch(:id), media.fetch(:sha256))
  end
end
