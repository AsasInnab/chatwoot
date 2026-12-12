require 'rails_helper'

RSpec.describe CloudVoice::PermissionDelivery do
  let(:message) { Message.new(message_type: :outgoing, status: :sent) }

  it 'waits for a delivery receipt even when Meta has returned a message ID' do
    expect(described_class.status(message)[:delivery]).to eq('pending')
    message.source_id = 'wamid.example'
    expect(described_class.status(message)[:delivery]).to eq('pending')
  end

  it 'treats both delivered and read as proof of delivery' do
    %i[delivered read].each do |status|
      message.status = status
      expect(described_class.status(message)[:delivery]).to eq('delivered')
    end
  end

  it 'returns only the numeric provider code on failure' do
    message.status = :failed
    message.external_error = '131042: Business eligibility payment issue'
    expect(described_class.status(message)).to eq(message_id: message.id, delivery: 'failed', code: 131_042)
  end

  it 'does not disclose deleted messages' do
    message.deleted = true
    expect { described_class.status(message) }.to raise_error(ActiveRecord::RecordNotFound)
  end
end
