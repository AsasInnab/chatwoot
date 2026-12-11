require 'rails_helper'

RSpec.describe 'WhatsApp announcement purpose', type: :request do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let(:admin) { create(:user, account: inbox.account, role: :administrator) }
  let(:agent) { create(:user, account: inbox.account, role: :agent) }
  let(:url) { "/api/v1/accounts/#{inbox.account_id}/inboxes/#{inbox.id}" }

  def update_purpose(value, user = admin)
    patch url, params: { cloud_voice_purpose: value }, headers: user.create_new_auth_token, as: :json
  end

  it 'persists the purpose without changing the channel and restores the server default' do
    with_modified_env CLOUD_VOICE_INBOX_IDS: inbox.id.to_s, CLOUD_VOICE_PURPOSE: 'support' do
      expect { update_purpose('  order   follow-up ') }.not_to(change { channel.reload.provider_config })
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('cloud_voice_purpose' => 'order follow-up', 'cloud_voice_default_purpose' => 'support')
      expect(CloudVoice.options(inbox.reload)[:purpose]).to eq('order follow-up')
      expect(CloudVoice.capture(inbox)[:purpose]).to eq('order follow-up')
      update_purpose(nil)
      expect(response).to have_http_status(:ok)
      expect(CloudVoice.capture(inbox.reload)[:purpose]).to eq('support')
    end
  end

  it 'rejects invalid input and retains the last value' do
    with_modified_env CLOUD_VOICE_INBOX_IDS: inbox.id.to_s do
      update_purpose('a' * 250)
      expect(response).to have_http_status(:ok)
      ['   ', 'a' * 251, false, ['test']].each do |bad_value|
        update_purpose(bad_value)
        expect(response).to have_http_status(:unprocessable_entity)
      end
      expect(inbox.reload.cloud_voice_purpose).to eq('a' * 250)
    end
  end

  it 'does not let assigned agents or admins of disabled inboxes change the purpose' do
    create(:inbox_member, user: agent, inbox: inbox)
    with_modified_env CLOUD_VOICE_INBOX_IDS: inbox.id.to_s do
      update_purpose('test', agent)
      expect(response).to have_http_status(:unauthorized)
    end
    with_modified_env CLOUD_VOICE_INBOX_IDS: '' do
      update_purpose('test')
      expect(response).to have_http_status(:unprocessable_entity)
    end
    expect(inbox.reload.cloud_voice_purpose).to be_nil
  end

  it 'persists optional message overrides separately from the announcement' do
    with_modified_env CLOUD_VOICE_INBOX_IDS: inbox.id.to_s do
      update_purpose('support')
      ['Can we call?', '', nil].each do |value|
        patch url, params: { cloud_voice_permission_message: value }, headers: admin.create_new_auth_token, as: :json
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to include('cloud_voice_permission_message' => value, 'cloud_voice_purpose' => 'support')
        expect(inbox.reload.cloud_voice_permission_message).to eq(value)
      end
      patch url, params: { cloud_voice_permission_message: 'x' * 1025 }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(inbox.reload.cloud_voice_permission_message).to be_nil
    end
  end
end
