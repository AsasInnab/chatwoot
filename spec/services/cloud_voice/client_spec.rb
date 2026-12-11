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
end
