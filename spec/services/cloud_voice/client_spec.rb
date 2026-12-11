require 'rails_helper'

RSpec.describe CloudVoice::Client do
  subject(:client) { described_class.new(channel) }

  let(:channel) { instance_double(Channel::Whatsapp, provider_config: { 'phone_number_id' => '111' }, api_headers: {}) }
  let(:media) { 'OggS test data' }
  let(:digest) { Digest::SHA256.new.update(media) }
  let(:url) { 'https://lookaside.fbsbx.com/whatsapp_business/attachments/?mid=222' }

  before do
    stub_request(:get, %r{https://graph.facebook.com/v[0-9.]+/222}).with(query: { phone_number_id: '111' })
      .to_return(body: { url: url }.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, url).to_return(body: media)
  end

  it 'accepts either exact SHA-256 encoding and rewinds the verified file' do
    [digest.hexdigest, digest.hexdigest.upcase, digest.base64digest].each do |checksum|
      client.download('222', checksum) { |file| expect(file.read).to eq(media) }
    end
  end

  it 'rejects mismatched and missing checksums before yielding any file' do
    [nil, '', 'ff' * 32, Digest::SHA256.base64digest('altered')].each do |checksum|
      expect { client.download('222', checksum) { raise 'unsafe download' } }.to raise_error(CloudVoice::ProviderError)
    end
  end

  it 'sends one native call permission prompt with only the requested optional body' do
    stub_request(:post, %r{https://graph.facebook.com/v[0-9.]+/111/messages})
      .to_return(body: { messages: [{ id: 'wamid.1' }] }.to_json, headers: { 'Content-Type' => 'application/json' })
    ['', 'May we call?'].each do |text|
      client.ask('123456789', text)
      prompt = { 'type' => 'call_permission_request', 'action' => { 'name' => 'call_permission_request' } }
      prompt['body'] = { 'text' => text } if text.present?
      expect(a_request(:post, %r{https://graph.facebook.com/v[0-9.]+/111/messages}).with do |request|
        JSON.parse(request.body).fetch('interactive') == prompt
      end).to have_been_made.once
    end
  end
end
