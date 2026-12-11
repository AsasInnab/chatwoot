namespace :cloud_voice do
  desc 'Enable WhatsApp Cloud calling and subscribe the selected inbox'
  task :enable, [:inbox_id] => :environment do |_, args|
    inbox = Inbox.find(args.fetch(:inbox_id))
    abort 'Check CLOUD_VOICE_INBOX_IDS, the inbox provider and any existing voice integration.' unless CloudVoice.enabled?(inbox)

    channel = inbox.channel
    secrets = MetaTokenVerifyConcern::CHANNEL_APP_SECRET_KEYS.filter_map { |key| channel.provider_config[key].presence }
    abort 'Configure the Meta app secret first.' if secrets.empty? && GlobalConfigService.load('WHATSAPP_APP_SECRET', nil).blank?

    CloudVoice.capture(inbox) if CloudVoice.purpose(inbox)
    CloudVoice.options(inbox)
    Whatsapp::WebhookSetupService.new(channel).register_callback
    CloudVoice::Client.new(channel).enable
    puts "Calling enabled for inbox #{inbox.id}. Verify the calls subscription in the Meta app dashboard."
  end
end
