require 'rails_helper'

RSpec.describe Meetings::GoogleCalendar do
  let(:account) { create(:account) }
  let(:connection) { MeetingCalendar.new(account: account, calendar_email: 'nick@example.com') }
  let(:meeting) do
    ConversationMeeting.new(conversation: create(:conversation, account: account), request_key: SecureRandom.uuid,
                            title: 'Coffee consultation', starts_at: 2.days.from_now, duration: 30,
                            calendar_email: connection.calendar_email, host_email: connection.calendar_email,
                            guest_email: 'buyer@example.net', description: 'Discuss sampling and delivery')
  end
  let(:client) { described_class.new(connection) }
  let(:url) { 'https://www.googleapis.com/calendar/v3/calendars/nick%40example.com/events' }

  before { allow(client).to receive(:access_token).and_return('fixture-access') }

  it 'uses a stable event ID and sends a calendar invitation with a new Meet conference' do
    stub = stub_request(:post, url).with(query: { conferenceDataVersion: '1', sendUpdates: 'all' },
                                         body: hash_including('id' => meeting.event_id, 'description' => meeting.description, 'attendees' => [{ 'email' => meeting.guest_email }],
                                                              'conferenceData' => hash_including('createRequest' => hash_including('requestId' => meeting.event_id))))
                                  .to_return(status: 200, body: { id: meeting.event_id }.to_json, headers: { 'Content-Type' => 'application/json' })
    expect(client.create(meeting)['id']).to eq(meeting.event_id)
    expect(stub).to have_been_requested.once
  end

  it 'reserves WhatsApp calls on the calendar without requesting a conference or requiring email' do
    meeting.assign_attributes(meeting_type: 'whatsapp', guest_email: nil)
    expect(client).to receive(:call) do |method, endpoint, body|
      expect([method, endpoint]).to eq([:post, url])
      expect(body).to include(location: 'WhatsApp call', attendees: [])
      expect(body).not_to have_key(:conferenceData)
      expect(body.dig(:reminders, :overrides)).to eq([{ method: 'popup', minutes: 15 }])
    end
    client.create(meeting)
  end

  it 'invites the guest and host to a physical location without a conference and notifies them of a move' do
    meeting.assign_attributes(meeting_type: 'in_person', location: 'Office 9, SCBD', host_email: 'host@example.net')
    meeting.save!
    query = { conferenceDataVersion: '1', sendUpdates: 'all' }
    attendees = [{ 'email' => meeting.guest_email }, { 'email' => meeting.host_email }]
    body = hash_including('location' => meeting.location, 'attendees' => attendees)
    creation = stub_request(:post, url).with(query: query, body: body) do |request|
      !JSON.parse(request.body).key?('conferenceData')
    end
    client.create(meeting)
    expect(creation).to have_been_requested.once

    meeting.location = 'Office 10, SCBD'
    change = stub_request(:patch, "#{url}/#{meeting.event_id}").with(query: query, body: hash_including('location' => meeting.location))
    client.reschedule(meeting)
    expect(change).to have_been_requested.once
  end

  it 'retrieves the matching event if Google already received the booking' do
    stub_request(:post, url).with(query: hash_including('sendUpdates' => 'all')).to_return(status: 409)
    stub_request(:get, "#{url}/#{meeting.event_id}")
      .to_return(status: 200, body: { id: meeting.event_id, extendedProperties: { private: { chatwootMeeting: meeting.event_id } } }.to_json,
                 headers: { 'Content-Type' => 'application/json' })
    expect(client.create(meeting)['id']).to eq(meeting.event_id)
  end

  it 'encrypts the offline grant and binds it to its account' do
    connection.refresh_token = 'fixture-secret'
    expect(connection.encrypted_grant).not_to include('fixture-secret')
    expect(connection.refresh_token).to eq('fixture-secret')
    connection.account_id += 1
    expect(connection.refresh_token).to be_nil
  end
end
