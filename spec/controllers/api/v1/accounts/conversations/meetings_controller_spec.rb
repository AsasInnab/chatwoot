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

  it 'tells the caller to connect a calendar before booking' do
    MeetingCalendar.find_by!(account: account).destroy!
    post path, params: booking, headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to include(
      'error' => 'calendar_required', 'message' => 'Connect a Google Calendar to this account before booking a meeting.'
    )
  end

  it 'identifies the missing address before contacting Google' do
    post path, params: booking.except(:location), headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to eq(
      'error' => 'invalid',
      'message' => 'Location is required for in-person meetings. Provide the venue or street address.',
      'errors' => { 'location' => ['is required for in-person meetings. Provide the venue or street address'] }
    )
    expect(calendar).not_to have_received(:create)
    expect(ConversationMeeting.exists?(request_key: booking[:request_key])).to be(false)
  end

  it 'explains how to request an in-person meeting when given an unsupported type' do
    post path, params: booking.merge(meeting_type: 'offline'), headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['errors']).to eq('meeting_type' => ['must be google_meet, whatsapp, or in_person. For in_person, include location'])
    expect(response.parsed_body['message']).to include('in_person')
    expect(calendar).not_to have_received(:create)
  end

  it 'reports all invalid fields together without returning submitted values' do
    params = booking.except(:request_key, :title).merge(duration: 0, starts_at: 1.hour.ago.iso8601, guest_email: 'not-an-email', location: '   ')
    post path, params: params, headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    errors = response.parsed_body.fetch('errors')
    expect(errors.keys).to match_array(%w[request_key title duration starts_at guest_email location])
    expect(errors['request_key']).to eq(['must be a UUID v4'])
    expect(errors['starts_at']).to eq(['must be in the future'])
    expect(response.body).not_to include('not-an-email')
    expect(calendar).not_to have_received(:create)
  end

  it 'reports a missing time only once and explains invalid request keys' do
    post path, params: booking.except(:starts_at).merge(request_key: 'invalid-key'), headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['errors']).to eq('starts_at' => ['must be a valid date and time'], 'request_key' => ['must be a UUID v4'])
  end

  it 'lets the caller correct a missing address and retry the same booking safely' do
    post path, params: booking.except(:location), headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    post path, params: booking, headers: headers, as: :json
    expect(response).to have_http_status(:success)
    id = response.parsed_body.fetch('id')
    post path, params: booking, headers: headers, as: :json
    expect(response.parsed_body.fetch('id')).to eq(id)
    expect(calendar).to have_received(:create).once
  end

  it 'explains that a video meeting cannot have a physical address' do
    post path, params: booking.merge(meeting_type: 'google_meet'), headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['errors']).to eq('location' => ['is only allowed for in_person meetings'])
  end

  it 'identifies the invalid field when an edit removes the address' do
    post path, params: booking, headers: headers, as: :json
    meeting = ConversationMeeting.find(response.parsed_body.fetch('id'))
    patch "#{path}/#{meeting.id}", params: { location: '' }, headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['errors'].keys).to eq(['location'])
    expect(meeting.reload.location).to eq('Tower A, floor 9')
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
