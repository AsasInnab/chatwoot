class CloudVoice::EventJob < ApplicationJob
  self.log_arguments = false
  queue_as :critical
  # Meta can post an answer or termination before the initiating HTTP request commits.
  retry_on ActiveRecord::RecordNotFound, wait: 1.second, attempts: 12 do |_, _|
    Rails.logger.warn('No matching private WhatsApp call note for webhook')
  end

  def perform(inbox_id, event, contact = nil)
    inbox = Inbox.find(inbox_id)
    return unless CloudVoice.enabled?(inbox) && inbox.account.active?
    return CloudVoice::Incoming.new(inbox, event, contact).ring if offer?(event)

    note = inbox.messages.find_by!(private: true, source_id: "cloud-voice/#{event.fetch('id')}")
    return if note.deleted

    session = CloudVoice::Session.new(note)
    note.with_lock do
      return if session.finished?
      return unless apply(session, event)
    end
    session.notify
  end

  private

  def offer?(event)
    event['event'] == 'connect' && event.dig('session', 'sdp_type') == 'offer'
  end

  def apply(session, event)
    case event['event'] || event['status']
    when 'connect'
      return false unless session.attributes['direction'] == 'outgoing' && event.dig('session', 'sdp_type') == 'answer'

      session.store_sdp('answer', event.fetch('session').fetch('sdp'))
    when 'ACCEPTED'
      session.change!('live') if session.state == 'dialing'
    when 'REJECTED'
      session.finish!('declined')
    when 'terminate'
      session.finish!(duration: event['duration'])
    else
      return false
    end
    true
  end
end
