require 'rails_helper'

RSpec.describe CloudVoice::Provision do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let(:settings) { { 'status' => 'NOT_SET' } }
  let(:phone) do
    {
      'id' => channel.provider_config['phone_number_id'], 'display_phone_number' => channel.phone_number,
      'platform_type' => 'CLOUD_API', 'status' => 'CONNECTED', 'is_on_biz_app' => false,
      'whatsapp_business_manager_messaging_limit' => 'TIER_2K',
      'webhook_configuration' => { 'phone_number' => "https://example.org/webhooks/whatsapp/#{channel.phone_number}" }
    }
  end
  let(:client) { instance_double(CloudVoice::Client, phone: phone, calling_settings: settings, subscribed?: true) }

  around do |example|
    with_modified_env CLOUD_VOICE_AUTO_ENABLE: 'true', CLOUD_VOICE_INBOX_IDS: '', FRONTEND_URL: 'https://example.org' do
      example.run
    end
  end

  before do
    allow(CloudVoice::Client).to receive(:new).and_return(client)
  end

  it 'only enables once and ties activation to this phone' do
    expect(client).to receive(:enable).once { settings['status'] = 'ENABLED' }
    expect(described_class.new(inbox).perform(dry_run: true)).to eq(:eligible)
    expect(CloudVoice.enabled?(inbox.reload)).to be(false)
    2.times { expect(described_class.new(inbox).perform).to eq(:enabled) }
    expect(CloudVoice.enabled?(inbox.reload)).to be(true)
    inbox.channel.provider_config['phone_number_id'] = '4321'
    expect(CloudVoice.enabled?(inbox)).to be(false)
  end

  it 'waits for Meta confirmation before exposing the button' do
    expect(client).to receive(:enable)
    expect(described_class.new(inbox).perform).to eq(:pending)
    expect(CloudVoice.enabled?(inbox.reload)).to be(false)
  end

  it 'respects an explicit opt-out after activation' do
    settings['status'] = 'ENABLED'
    expect(CloudVoice::ProvisionJob.perform_now(inbox.id)).to eq(:enabled)
    settings['status'] = 'DISABLED'
    expect(CloudVoice::ProvisionJob.perform_now(inbox.id)).to eq(:disabled)
    expect(CloudVoice.enabled?(inbox.reload)).to be(false)
  end

  it 'skips coexistence, low tiers and mismatched callbacks' do
    phone['is_on_biz_app'] = true
    expect(described_class.new(inbox).perform).to eq(:ineligible)
    phone['is_on_biz_app'] = false
    phone['whatsapp_business_manager_messaging_limit'] = 'TIER_250'
    expect(described_class.new(inbox).perform).to eq(:ineligible)
    phone['whatsapp_business_manager_messaging_limit'] = 'TIER_10K'
    phone['webhook_configuration']['phone_number'] = 'https://elsewhere.example.org'
    expect(described_class.new(inbox).perform).to eq(:wrong_callback)
  end

  it 'leaves SIP and missing app subscriptions alone' do
    settings['sip'] = { 'status' => 'ENABLED' }
    expect(described_class.new(inbox).perform).to eq(:disabled)
    settings.delete('sip')
    allow(client).to receive(:subscribed?).and_return(false)
    expect(described_class.new(inbox).perform).to eq(:unsubscribed)
  end

  it 'preserves manually configured inboxes' do
    with_modified_env CLOUD_VOICE_INBOX_IDS: inbox.id.to_s do
      expect(described_class.new(inbox).perform).to eq(:manual)
      expect(CloudVoice.enabled?(inbox)).to be(true)
    end
  end
end
