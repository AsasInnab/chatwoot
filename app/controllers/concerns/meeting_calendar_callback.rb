module MeetingCalendarCallback
  private

  def connect_meeting_calendar
    stored = cookies.encrypted[:meeting_authorization]
    cookies.delete(:meeting_authorization)
    return head :forbidden unless stored

    state, verifier, account_id, user_id = JSON.parse(stored)
    return head :forbidden unless ActiveSupport::SecurityUtils.secure_compare(state, params[:state].to_s)
    return head :forbidden unless AccountUser.joins(:account).merge(Account.active).exists?(account_id: account_id, user_id: user_id, role: :administrator)

    destination = "/app/accounts/#{account_id}/settings/general"
    return redirect_to("#{destination}?meeting_calendar=declined#meetings") if params[:error].present?

    email, token = Meetings::GoogleCalendar.new.exchange(params.require(:code), verifier)
    connection = MeetingCalendar.find_or_initialize_by(account_id: account_id)
    connection.assign_attributes(calendar_email: email, refresh_token: token)
    connection.save!
    redirect_to "#{destination}?meeting_calendar=connected#meetings"
  rescue Meetings::GoogleCalendar::Error, OAuth2::Error, Faraday::Error
    redirect_to "#{destination}?meeting_calendar=failed#meetings"
  end
end
