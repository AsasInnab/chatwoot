class Channels::Whatsapp::HealthSyncJob < ApplicationJob
  queue_as :low

  def perform(whatsapp_channel)
    Whatsapp::HealthService.new(whatsapp_channel).sync_health_status!
    if CloudVoice.auto_enable? && whatsapp_channel.inbox
      CloudVoice::ProvisionJob.perform_later(whatsapp_channel.inbox.id)
    end
  rescue Whatsapp::HealthService::ApiError, ArgumentError
    nil
  end
end
