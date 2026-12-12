class CloudVoice::LinkHistoryJob < ApplicationJob
  queue_as :low

  def perform(main_id, calling_id)
    main = Inbox.find_by(id: main_id, calling_inbox_id: calling_id)
    return unless main && main.account.active?

    calling = main.account.inboxes.find(calling_id)
    calling.messages.reorder(nil).where(private: true)
           .where("source_id LIKE 'cloud-voice/%' AND additional_attributes -> 'cloud_voice' IS NOT NULL")
           .find_each do |call|
      CloudVoice::MirrorJob.perform_now(call.id, main.id, historical: true)
    end

    # Message stores content_attributes as serialized JSON on older installations.
    # Use the model to check the actual permission value, never the displayed text.
    calling.messages.incoming.reorder(nil).where(private: false)
           .where("content_attributes::text LIKE '%cloud_voice_permission%'").find_each do |reply|
      next unless reply.content_attributes['cloud_voice_permission'] == 'accept'

      CloudVoice::MirrorJob.perform_now(reply.id, main.id, historical: true)
    end
  end
end
