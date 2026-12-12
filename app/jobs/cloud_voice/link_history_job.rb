class CloudVoice::LinkHistoryJob < ApplicationJob
  queue_as :low

  def perform(main_id, calling_id)
    main = Inbox.find_by(id: main_id, calling_inbox_id: calling_id)
    return unless main && main.account.active?

    # Only existing calls, never past customer messages or permission replies.
    calling = main.account.inboxes.find(calling_id)
    calling.messages.reorder(nil).where(private: true)
           .where("source_id LIKE 'cloud-voice/%' AND additional_attributes -> 'cloud_voice' IS NOT NULL")
           .find_each do |call|
      CloudVoice::MirrorJob.perform_now(call.id, main.id, historical: true)
    end
  end
end
