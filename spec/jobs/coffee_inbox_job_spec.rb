require 'rails_helper'

RSpec.describe CoffeeInboxJob do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox }
  let(:chat) { create(:conversation, account: account, inbox: inbox) }
  let(:first) { incoming }

  def incoming
    create(:message, account: account, inbox: inbox, conversation: chat, sender: chat.contact)
  end

  def deliver(message)
    described_class.perform_now(chat.id, message.id, Time.now.to_f)
  end

  around do |example|
    Tempfile.create('inbox') do |config|
      config.write({ enabled: true, since: 1.hour.ago.iso8601 }.to_json)
      config.flush
      with_modified_env(COFFEE_INBOX_CONFIG: config.path, COFFEE_INBOX_ACCOUNT_ID: account.id.to_s,
                        COFFEE_INBOX_ID: inbox.id.to_s, COFFEE_INBOX_NICK_ID: '123') { example.run }
    end
  end

  before { allow(described_class).to receive(:deliver) }

  it 'sends only IDs and the event type, distinguishing the first inbound message from follow-ups' do
    deliver(first)
    expect(described_class).to have_received(:deliver).with(anything, {
      account_id: account.id, inbox_id: inbox.id, conversation_id: chat.display_id,
      message_id: first.id, event_id: "message-#{first.id}", event: 'new_prospect'
    })
    deliver(incoming)
    expect(described_class).to have_received(:deliver).with(anything, hash_including(event: 'message_created'))
  end

  it 'ignores private messages and inbox or account mismatches' do
    deliver(create(:message, account: account, inbox: inbox, conversation: chat, message_type: :outgoing, private: true))
    with_modified_env(COFFEE_INBOX_ID: '0') { deliver(first) }
    with_modified_env(COFFEE_INBOX_ACCOUNT_ID: '0') { deliver(first) }
    expect(described_class).not_to have_received(:deliver)
  end

  it 'checks current ownership again before delivery and ignores stale handovers' do
    first
    chat.update_labels(['nick-handling'])
    deliver(first)
    expect(described_class).to have_received(:deliver).with(anything, hash_including(event: 'message_created'))
    described_class.perform_now(chat.id, nil, 2.hours.ago.to_f)
    described_class.perform_now(chat.id, nil, Time.now.to_f)
    chat.update_labels([])
    described_class.perform_now(chat.id, nil, Time.now.to_f)
    expect(described_class).to have_received(:deliver).with(anything, hash_including(event: 'handover')).once
  end

  it 'does not trigger a handover on unrelated label edits' do
    listener = CoffeeInboxListener.instance
    allow(described_class).to receive(:perform_later)
    changes = { label_list: [%w[nick-handling], %w[nick-handling priority]] }
    listener.conversation_updated(Events::Base.new('conversation.updated', Time.current, conversation: chat, changed_attributes: changes))
    expect(described_class).not_to have_received(:perform_later)
  end
end
