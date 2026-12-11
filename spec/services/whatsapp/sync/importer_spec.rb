require 'rails_helper'

RSpec.describe Whatsapp::Sync::Importer do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let(:source) { '16505551234' }
  let(:phone) { "+#{source}" }
  let(:name) { 'Sample contact' }
  let(:contact) { { 'type' => 'contact', 'action' => 'add', 'contact' => { 'phone_number' => source, 'full_name' => name } } }
  let(:messages) do
    Array.new(22) do |n|
      { 'from' => n.even? ? source : channel.phone_number.delete_prefix('+'), 'timestamp' => (1_700_000_000 + n).to_s,
        'type' => 'text', 'id' => "wamid.sync.#{n}", 'text' => { 'body' => "Example #{n}" } }
    end
  end

  def history(items)
    { 'history' => [{ 'threads' => [{ 'id' => source, 'messages' => items }] }] }
  end

  it 'keeps the original timestamps, direction and stable pagination across out-of-order replays' do
    with_modified_env WHATSAPP_SYNC_INBOX_IDS: inbox.id.to_s do
      importer = described_class.new(inbox)
      importer.perform(history(messages.last(20)))
      importer.perform(history(messages))
      importer.perform('state_sync' => [contact])
      chat = inbox.conversations.sole
      expect(chat).to be_resolved
      expect(chat.contact.name).to eq(name)
      expect(chat.messages.count).to eq(22)
      expect(chat.messages.incoming.count).to eq(11)
      page = MessageFinder.new(chat, {}).perform
      older = MessageFinder.new(chat, before: page.first.id).perform
      expect((older + page).map(&:source_id)).to eq(messages.pluck('id'))
      expect(older.first.created_at.to_i).to eq(1_700_000_000)
    end
  end

  it 'preserves CRM changes and contacts removed on the phone' do
    importer = described_class.new(inbox)
    importer.perform('state_sync' => [contact])
    person = inbox.account.contacts.find_by!(phone_number: phone)
    person.update_column(:name, 'CRM name')
    importer.perform('state_sync' => [contact, contact.merge('action' => 'remove')])
    expect(person.reload.name).to eq('CRM name')
    expect(inbox.conversations).to be_empty
  end

  it 'records a declined request without creating conversations' do
    value = { 'history' => [{ 'errors' => [{ 'code' => 2_593_109 }] }] }
    expect(described_class.new(inbox).perform(value)[:errors]).to eq([2_593_109])
    expect(inbox.conversations).to be_empty
  end
end
