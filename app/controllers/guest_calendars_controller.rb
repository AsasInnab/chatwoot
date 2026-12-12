class GuestCalendarsController < ActionController::Base
  def show
    response.headers['Cache-Control'] = 'private, no-store'
    response.headers['Referrer-Policy'] = 'no-referrer'
    response.headers['X-Robots-Tag'] = 'noindex, nofollow, noarchive'
    token = params[:token]
    if token.is_a?(String) && token.match?(/\A[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\z/)
      meeting = ConversationMeeting.find_by(invitation_token: token)
    end
    unless meeting&.shareable?
      return render :show, formats: [:html], layout: false, status: :gone
    end

    @meeting = meeting
    @invite = Meetings::GuestInvitation.new(meeting)
    if params[:format] == 'ics'
      send_data @invite.ical, type: 'text/calendar; charset=utf-8', filename: 'meeting.ics'
    else
      render :show, formats: [:html], layout: false
    end
  end
end
