class WhatsappSyncJob < ApplicationJob
  queue_as :low

  def perform(id)
    batch = WhatsappSyncBatch.find_by(id: id)
    return unless batch && !batch.completed_at

    # Each thread commits independently. Replays are safe after interruption.
    return unless batch.current_channel?

    result = Whatsapp::Sync::Importer.new(batch.inbox).perform(batch.payload.fetch('value'))
    # Keep conflicted records available for a scoped retry. A successful import
    # leaves only counts, phase progress and the deduplication fingerprint.
    retained = result[:errors].any? { |code| code.to_s.end_with?('_conflict') }
    batch.update!(payload: retained ? batch.payload : nil, completed_at: Time.current, result: result)
  rescue Whatsapp::Sync::Importer::MissingMediaMessage
    raise if executions >= 15

    retry_job wait: 1.minute
  end
end
