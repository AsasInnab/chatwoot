require 'rails_helper'

RSpec.describe 'Conversation meetings', type: :request do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:headers) { agent.create_new_auth_token }
  let(:path) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/meetings" }
  let(:calendar) { instance_double(Meetings::GoogleCalendar) }
  let(:booking) do
    { meeting_type: 'in_person', location: '  Tower A, floor 9  ', title: 'Coffee samples', request_key: SecureRandom.uuid,
      starts_at: 2.days.from_now.iso8601, duration: 30, guest_email: 'guest@example.org' }
  end

  before do
    create(:inbox_member, inbox: conversation.inbox, user: agent)
    MeetingCalendar.create!(account: account, calendar_email: 'host@example.org', refresh_token: 'test-grant')
    allow(Meetings::GoogleCalendar).to receive(:new).and_return(calendar)
    allow(calendar).to receive(:create) { |meeting| { 'location' => meeting.location } }
  end

  it 'requires a meeting address before contacting Google' do
    post path, params: booking.merge(location: '   '), headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(ConversationMeeting.exists?(request_key: booking[:request_key])).to be(false)
  end

  it 'schedules without a conference and updates the same private card on a move' do
    post path, params: booking, headers: headers, as: :json
    expect(response).to have_http_status(:success)
    expect(response.parsed_body).to include('status' => 'scheduled', 'meet_url' => nil, 'location' => 'Tower A, floor 9')
    meeting = ConversationMeeting.find(response.parsed_body.fetch('id'))
    card = conversation.messages.find_by!(id: meeting.message_id, private: true)

    allow(calendar).to receive(:reschedule) { |row| { 'location' => row.location } }
    patch "#{path}/#{meeting.id}", params: { location: 'Tower B' }, headers: headers, as: :json
    expect(response.parsed_body['calendar_file']).to include('LOCATION:Tower B')
    expect(card.reload.additional_attributes.dig('scheduled_meeting', 'location')).to eq('Tower B')

    patch "#{path}/#{meeting.id}", params: { location: '' }, headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(meeting.reload.location).to eq('Tower B')
    expect(calendar).to have_received(:reschedule).once
  end

  it 'refreshes changes from the organizer and stops sharing a removed location' do
    post path, params: booking.merge(guest_email: ''), headers: headers, as: :json
    meeting = ConversationMeeting.find(response.parsed_body.fetch('id'))
    expect(meeting.guest_email).to be_nil
    allow(calendar).to receive(:fetch).and_return({ 'location' => 'Tower C' }, {})
    post "#{path}/#{meeting.id}/refresh", headers: headers, as: :json
    expect(meeting.reload.location).to eq('Tower C')
    expect(response.parsed_body['calendar_url']).to include('location=Tower+C')

    post "#{path}/#{meeting.id}/refresh", headers: headers, as: :json
    expect(meeting.reload.location).to be_nil
    expect(response.parsed_body).not_to have_key('calendar_url')
  end
end
