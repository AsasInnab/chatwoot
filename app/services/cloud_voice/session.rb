# A private note is the durable call log and row lock. SDP only lives in Redis during negotiation.
class CloudVoice::Session
  attr_reader :note

  def self.create!(conversation, call_id, agent: nil, capture: false, main: nil)
    direction = agent ? 'outgoing' : 'incoming'
    state = agent ? 'dialing' : 'ringing'
    attributes = { 'direction' => direction, 'state' => state, 'capture' => capture,
                   'signature' => signature(conversation, call_id) }
    attributes['main_id'] = main.id if main
    note = conversation.messages.create!(account_id: conversation.account_id, inbox_id: conversation.inbox_id,
                                         private: true, message_type: :outgoing, sender: agent, source_id: "cloud-voice/#{call_id}",
                                         additional_attributes: { 'cloud_voice' => attributes }, content: I18n.t("cloud_voice.#{state}"))
    new(note)
  end

  def self.signature(conversation, call_id)
    OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base, "cloud-voice/#{conversation.id}/#{call_id}")
  end

  def initialize(note)
    @note = note
    raise ActiveRecord::RecordNotFound unless note.private? && !note.deleted && attributes &&
                                              attributes['signature'] == self.class.signature(note.conversation, call_id)
  end

  def attributes
    note.additional_attributes&.dig('cloud_voice')
  end

  def call_id
    note.source_id.to_s.delete_prefix('cloud-voice/')
  end

  def state
    attributes['state']
  end

  def pending?
    %w[ringing dialing connecting].include?(state)
  end

  def finished?
    !pending? && state != 'live'
  end

  def store_sdp(type, sdp)
    Redis::Alfred.setex("cloud-voice:#{note.id}:#{type}", sdp, 120)
  end

  def sdp(type)
    Redis::Alfred.get("cloud-voice:#{note.id}:#{type}")
  end

  def view(user)
    info = { id: note.id, state: state, conversation_id: note.conversation.display_id, name: note.conversation.contact.name,
             capture: attributes['capture'], direction: attributes['direction'] }
    return info.merge(state: 'taken') if note.sender_id && note.sender_id != user.id
    return info if finished?

    info[:offer] = sdp('offer') if state == 'ringing'
    info[:answer] = sdp('answer') if attributes['direction'] == 'outgoing'
    info.merge(CloudVoice.options(note.inbox))
  end

  def change!(status, **changes)
    data = attributes.merge(changes.stringify_keys, 'state' => status)
    data['started'] ||= Time.current.to_i if status == 'live'
    text = I18n.t("cloud_voice.#{status}")
    text += " · #{I18n.t('cloud_voice.archiving')}" if status == 'live' && data['capture']
    seconds = data['seconds']
    text += " · #{seconds.to_i / 60}:#{format('%02d', seconds.to_i % 60)}" if seconds
    note.update!(content: text, additional_attributes: note.additional_attributes.merge('cloud_voice' => data))
  end

  def finish!(status = nil, duration: nil)
    return if finished?

    status ||= if state == 'live' || duration.to_i.positive?
                 'ended'
               elsif attributes['direction'] == 'incoming'
                 'missed'
               else
                 'unanswered'
               end
    seconds = duration || (Time.current.to_i - attributes['started'] if attributes['started'])
    change!(status, seconds: seconds)
  end

  def notify
    # Never send caller details or session descriptions over a shared event stream.
    recipients = note.inbox.assignable_agents.map(&:pubsub_token)
    ActionCableBroadcastJob.perform_later(recipients, 'cloud_voice.changed', { account_id: note.account_id, id: note.id })
  end

  def schedule_timeout
    CloudVoice::TimeoutJob.set(wait: 90.seconds).perform_later(note.id)
  end
end
