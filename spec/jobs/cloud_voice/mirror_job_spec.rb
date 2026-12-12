require 'rails_helper'

RSpec.describe CloudVoice::MirrorJob do
  let(:account) { create(:account) }
  let(:main) { whatsapp_inbox }
  let(:line) { whatsapp_inbox }
  let(:customer) { create(:contact, account: account, phone_number: '+14155550111') }
  let(:chat) { conversation_in(main) }
  let(:calls) { conversation_in(line) }

  def whatsapp_inbox
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
  end

  def conversation_in(inbox)
    binding = inbox.contact_inboxes.create!(contact: customer, source_id: '14155550111')
    create(:conversation, account: account, inbox: inbox, contact: customer, contact_inbox: binding)
  end

  def incoming(attributes = {})
    calls.messages.create!(account: account, inbox: line, sender: customer, message_type: :incoming,
                           content: 'Hello', content_attributes: attributes)
  end

  before do
    main.update!(calling_inbox: line)
    chat
  end

  it 'keeps a single private reference through ringing, missed call and retries' do
    session = CloudVoice::Session.create!(calls, 'incoming')
    described_class.perform_now(session.note.id, main.id)
    session.finish!
    described_class.perform_now(session.note.id, main.id)
    expect(chat.messages.pluck(:source_id, :private)).to eq([["linked-voice/#{session.note.id}", true]])
    expect(chat.reload.can_reply?).to be_falsey
  end

  it 'shows each message once and sends one redirect without opening the main reply window' do
    messages = [incoming, incoming]
    messages.each { |message| 2.times { described_class.perform_now(message.id, main.id) } }
    expect(chat.messages.pluck(:source_id)).to match_array(messages.map { |message| "linked-voice/#{message.id}" })
    expect(calls.messages.outgoing.count).to eq(1)
    expect(calls.messages.outgoing.first.content).to include("https://wa.me/#{main.channel.phone_number.delete_prefix('+')}")
    expect(chat.reload.can_reply?).to be_falsey
  end

  it 'keeps the main copy and notification while pausing redirects only on the selected calling line' do
    agent = create(:user, account: account, role: :administrator)
    main.update!(calling_notifier: agent)
    message = incoming
    with_modified_env CLOUD_VOICE_PAUSED_REDIRECT_INBOX_IDS: "#{main.id + line.id}, #{line.id}" do
      described_class.perform_now(message.id, main.id)
    end

    marker = chat.messages.find_by!(source_id: "linked-voice/#{message.id}", private: true)
    expect(agent.notifications.where(primary_actor: chat, secondary_actor: marker).count).to eq(1)
    expect(calls.messages.outgoing).to be_empty

    with_modified_env CLOUD_VOICE_PAUSED_REDIRECT_INBOX_IDS: main.id.to_s do
      described_class.perform_now(message.id, main.id)
      expect(calls.messages.outgoing).to be_empty
      described_class.perform_now(incoming.id, main.id)
      expect(calls.messages.outgoing.count).to eq(1)
    end
  end

  it 'shows a grant once without redirecting the customer or opening the main reply window' do
    grant = incoming(cloud_voice_permission: 'accept')
    2.times { described_class.perform_now(grant.id, main.id) }
    expect(chat.messages.pluck(:source_id, :private)).to eq([["linked-voice/#{grant.id}", true]])
    expect(calls.messages.outgoing).to be_empty
    expect(chat.reload.can_reply?).to be_falsey
  end

  it 'backfills only explicit grants, preserving their time without sending replies' do
    grant = incoming(cloud_voice_permission: 'accept')
    incoming(cloud_voice_permission: 'reject')
    incoming.update!(content: I18n.t('cloud_voice.approved'))
    2.times { CloudVoice::LinkHistoryJob.perform_now(main.id, line.id) }
    expect(chat.messages.sole.source_id).to eq("linked-voice/#{grant.id}")
    expect(chat.messages.sole.created_at).to eq(grant.reload.created_at)
    expect(calls.messages.outgoing).to be_empty
  end

  it 'ignores declined permission and stale work after unlinking' do
    described_class.perform_now(incoming(cloud_voice_permission: 'reject').id, main.id)
    main.update!(calling_inbox: nil)
    described_class.perform_now(incoming.id, main.id)
    expect(chat.messages).to be_empty
    expect(calls.messages.outgoing).to be_empty
  end
end
