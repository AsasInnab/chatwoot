# Meta controls eligibility. Only activate unconfigured numbers already routed to this installation.
class CloudVoice::Provision
  CALLING_TIERS = %w[TIER_2K TIER_10K TIER_100K TIER_UNLIMITED].freeze

  def initialize(inbox)
    @inbox = inbox
    @channel = inbox.channel
    @config = @channel.provider_config.to_h
  end

  def perform(dry_run: false)
    return :skipped unless CloudVoice.auto_enable? && CloudVoice.supported?(@inbox) && @inbox.account.active?
    return :manual if CloudVoice.inbox_ids.include?(@inbox.id)
    return :inactive if inactive?
    return :unconfigured unless @config.values_at('api_key', 'phone_number_id', 'business_account_id').all?(&:present?)

    @client = CloudVoice::Client.new(@channel)
    phone = @client.phone
    return :ineligible unless eligible?(phone)
    return :wrong_callback unless routed_here?(phone)

    check_settings(@client.calling_settings, dry_run)
  end

  private

  def check_settings(settings, dry_run)
    return :disabled if settings['status'] == 'DISABLED' || settings.dig('sip', 'status') == 'ENABLED'
    return :restricted if settings['restrictions'].present?
    return :unknown unless %w[NOT_SET ENABLED].include?(settings['status'])
    return :unsubscribed unless subscribed?
    return settings['status'] == 'ENABLED' ? :already_enabled : :eligible if dry_run

    activate(settings)
  end

  def inactive?
    GlobalConfig.get_value('INACTIVE_WHATSAPP_NUMBERS').to_s.split(',').map(&:strip).include?(@channel.phone_number)
  end

  def eligible?(phone)
    phone['id'].to_s == @config['phone_number_id'].to_s && phone['status'] == 'CONNECTED' &&
      phone['platform_type'] == 'CLOUD_API' && phone['is_on_biz_app'] == false &&
      CALLING_TIERS.include?(phone['whatsapp_business_manager_messaging_limit']) &&
      Whatsapp::WebhookChannelFinderService.new(display_phone_number: phone['display_phone_number'], phone_number_id: phone['id']).perform == @channel
  end

  def routed_here?(phone)
    webhook = phone['webhook_configuration'].to_h
    callback = webhook['phone_number'].presence || webhook['whatsapp_business_account'].presence || webhook['application']
    callback == "#{ENV.fetch('FRONTEND_URL')}/webhooks/whatsapp/#{@channel.phone_number}"
  end

  def subscribed?
    global_app_id = GlobalConfigService.load('WHATSAPP_APP_ID', nil).to_s
    app_id = @config['app_id'].presence&.to_s || global_app_id
    secret = MetaTokenVerifyConcern::CHANNEL_APP_SECRET_KEYS.filter_map { |key| @config[key].presence }.first
    secret ||= GlobalConfigService.load('WHATSAPP_APP_SECRET', nil) if app_id == global_app_id
    @client.subscribed?(app_id, secret)
  end

  def activate(settings)
    if settings['status'] == 'NOT_SET'
      @client.enable
      return :pending unless @client.calling_settings['status'] == 'ENABLED'
    end

    phone_id = @config['phone_number_id'].to_s
    return :changed unless @inbox.reload.channel == @channel && @inbox.channel.provider_config['phone_number_id'].to_s == phone_id

    @inbox.update!(cloud_voice_phone_id: phone_id) if @inbox.cloud_voice_phone_id != phone_id
    :enabled
  end
end
