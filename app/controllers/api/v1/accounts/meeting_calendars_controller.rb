class Api::V1::Accounts::MeetingCalendarsController < Api::V1::Accounts::BaseController
  before_action :check_admin_authorization?, except: :show

  def show
    connection = MeetingCalendar.find_by(account: Current.account)
    host_email = connection&.host_email.presence || connection&.calendar_email
    host = Current.account.users.find_by(email: host_email.downcase) if host_email.present?
    render json: { account_name: Current.account.name, host_name: host&.available_name, connected: connection.present?, calendar_email: connection&.calendar_email, host_email: connection&.host_email,
                   admin: Current.account_user&.administrator? == true }
  end

  def authorize_google
    state = "meeting.#{SecureRandom.urlsafe_base64(32)}"
    verifier = SecureRandom.urlsafe_base64(48)
    challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
    cookies.encrypted[:meeting_authorization] = {
      value: [state, verifier, Current.account.id, Current.user.id].to_json, httponly: true, same_site: :lax,
      secure: request.ssl?, expires: 10.minutes.from_now
    }
    render json: { url: Meetings::GoogleCalendar.new.authorization_url(state, challenge) }
  end

  def update
    connection = MeetingCalendar.find_by!(account: Current.account)
    connection.update!(host_email: params[:host_email].to_s.strip.presence)
    show
  end
end
