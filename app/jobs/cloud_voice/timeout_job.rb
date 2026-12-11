class CloudVoice::TimeoutJob < ApplicationJob
  queue_as :high

  def perform(id)
    note = Message.find_by(id: id, private: true)
    return unless note && !note.deleted && CloudVoice.enabled?(note.inbox)

    session = CloudVoice::Session.new(note)
    note.with_lock do
      return unless session.pending?

      session.finish!
    end
    session.notify
    CloudVoice::Client.new(note.inbox.channel).call('terminate', call_id: session.call_id)
  rescue CloudVoice::ProviderError => e
    Rails.logger.warn("WhatsApp call timeout for note #{id}, Graph code #{e.message}")
  end
end
