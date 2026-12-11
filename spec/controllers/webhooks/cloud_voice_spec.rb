require 'rails_helper'

RSpec.describe 'Cloud Voice webhook routing', type: :request do
  let(:secret) { 'local-test-secret' }
  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false,
                              provider_config: { 'app_secret' => secret })
  end
  let(:metadata) { { phone_number_id: channel.provider_config['phone_number_id'], display_phone_number: channel.phone_number.delete_prefix('+') } }
  let(:event) { { id: 'wacid.1', event: 'connect', session: { sdp_type: 'offer', sdp: 'example' } } }
  let(:changes) do
    [{ field: 'tracking_events', value: { metadata: metadata } },
     { field: 'calls', value: { metadata: metadata, calls: [event] } },
     { field: 'messages', value: { metadata: metadata, messages: [{ id: 'wamid.1' }] } }]
  end
  let(:body) { { object: 'whatsapp_business_account', entry: [{ id: channel.provider_config['business_account_id'], changes: changes }] }.to_json }
  let(:path) { "/webhooks/whatsapp/#{channel.phone_number}" }
  let(:signature) { "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', secret, body)}" }

  before do
    allow(CloudVoice::EventJob).to receive(:perform_later)
    allow(Webhooks::WhatsappEventsJob).to receive(:perform_later)
  end

  it 'validates the signature before dispatching the call and preserves ordinary messages' do
    with_modified_env CLOUD_VOICE_INBOX_IDS: channel.inbox.id.to_s do
      post path, params: body, headers: { 'CONTENT_TYPE' => 'application/json', 'X-Hub-Signature-256' => signature }
    end
    expect(response).to have_http_status(:ok)
    expect(CloudVoice::EventJob).to have_received(:perform_later).with(channel.inbox.id, event.deep_stringify_keys, nil).once
    expect(Webhooks::WhatsappEventsJob).to have_received(:perform_later).once do |payload|
      expect(payload.dig(:entry, 0, :changes, 0, :field)).to eq('messages')
      expect(payload).not_to have_key(:webhook_token)
    end
  end

  %w[call_transcript_available call_transcription_available].each do |event_name|
    context "when Meta delivers #{event_name}" do
      let(:event) { { id: 'wacid.1', event: event_name, call_transcript: { document: { id: '123', sha256: 'ab' * 32 } } } }

      it 'queues the private transcript download' do
        allow(CloudVoice::ArchiveJob).to receive(:perform_later)
        with_modified_env CLOUD_VOICE_INBOX_IDS: channel.inbox.id.to_s do
          post path, params: body, headers: { 'CONTENT_TYPE' => 'application/json', 'X-Hub-Signature-256' => signature }
        end
        expect(response).to have_http_status(:ok)
        expect(CloudVoice::ArchiveJob).to have_received(:perform_later).with(channel.inbox.id, 'wacid.1', 'transcript', '123', 'ab' * 32).once
      end
    end
  end

  it 'rejects a forged signature without enqueuing either job' do
    with_modified_env CLOUD_VOICE_INBOX_IDS: channel.inbox.id.to_s do
      post path, params: body, headers: { 'CONTENT_TYPE' => 'application/json', 'X-Hub-Signature-256' => 'sha256=bad' }
    end
    expect(response).to have_http_status(:unauthorized)
    expect(CloudVoice::EventJob).not_to have_received(:perform_later)
    expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
  end
end
