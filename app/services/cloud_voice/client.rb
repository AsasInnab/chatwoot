class CloudVoice::Client
  def initialize(channel)
    @channel = channel
    @number = channel.provider_config.fetch('phone_number_id')
    raise CloudVoice::Invalid unless @number.to_s.match?(/\A\d+\z/)

    @base = "https://graph.facebook.com/#{ENV.fetch('CLOUD_VOICE_GRAPH_VERSION', 'v25.0')}"
  end

  def enable
    post('settings', calling: { status: 'ENABLED' })
  end

  def phone
    fields = %w[id status platform_type is_on_biz_app display_phone_number whatsapp_business_manager_messaging_limit webhook_configuration]
    request(:get, @number, query: { fields: fields.join(',') })
  end

  def calling_settings
    request(:get, "#{@number}/settings").fetch('calling', {})
  end

  def subscribed?(app_id, secret)
    waba = @channel.provider_config['business_account_id'].to_s
    raise CloudVoice::Invalid unless [app_id, waba].all? { |id| id.match?(/\A\d+\z/) } && secret.present?

    apps = request(:get, "#{waba}/subscribed_apps").fetch('data', [])
    return false unless apps.any? { |app| app.dig('whatsapp_business_api_data', 'id') == app_id }

    headers = { 'Authorization' => "Bearer #{app_id}|#{secret}" }
    subscriptions = request(:get, "#{app_id}/subscriptions", headers: headers).fetch('data', [])
    subscriptions.any? do |entry|
      entry['active'] && entry['object'] == 'whatsapp_business_account' &&
        entry.fetch('fields', []).any? { |field| field['name'] == 'calls' }
    end
  end

  def permissions(address)
    query = address.match?(RegexHelper::WHATSAPP_BSUID_REGEX) ? { recipient: address } : { user_wa_id: address }
    data = request(:get, "#{@number}/call_permissions", query: query)
    data.fetch('actions').filter_map { |item| item['action_name'] if item['can_perform_action'] == true }
  end

  def ask(address, text)
    button = 'call_permission_request'
    interactive = { type: button, action: { name: button } }
    interactive[:body] = { text: text } if text.present?
    post('messages', messaging_product: 'whatsapp', **recipient(address), recipient_type: 'individual',
                     type: 'interactive', interactive: interactive)
  end

  def dial(address, sdp, capture)
    data = call('connect', **recipient(address), session: { sdp_type: 'offer', sdp: sdp }, **archive(capture))
    data.dig('calls', 0, 'id').presence || raise(CloudVoice::ProviderError)
  end

  def answer(id, action, sdp, capture: false)
    call(action, call_id: id, session: { sdp_type: 'answer', sdp: sdp }, **archive(capture))
  end

  def call(action, **params)
    post('calls', messaging_product: 'whatsapp', action: action, **params)
  end

  # Resolve a fresh URL through Graph, never forward the bearer token to a webhook-supplied URL.
  def download(id, checksum)
    raise CloudVoice::Invalid unless id.to_s.match?(/\A\d+\z/)

    data = request(:get, id, query: { phone_number_id: @number })
    url = URI.parse(data.fetch('url'))
    raise CloudVoice::Invalid unless url.is_a?(URI::HTTPS) && url.host == 'lookaside.fbsbx.com' && url.port == 443 && !url.userinfo

    file = Tempfile.new('whatsapp-call', binmode: true)
    digest = Digest::SHA256.new
    response = HTTParty.get(url.to_s, headers: @channel.api_headers, follow_redirects: false, stream_body: true, timeout: 60) do |chunk|
      raise CloudVoice::Invalid if file.size + chunk.bytesize > 100.megabytes

      file.write(chunk)
      digest.update(chunk)
    end
    raise CloudVoice::ProviderError unless response.success? && file.size.positive? && valid_checksum?(digest, checksum)

    file.rewind
    yield file
  ensure
    file&.close!
  end

  private

  # Live calls can include a hexadecimal SHA-256 instead of the documented Base64.
  def valid_checksum?(digest, checksum)
    return false unless checksum.is_a?(String)
    return digest.hexdigest == checksum.downcase if checksum.match?(/\A[0-9a-f]{64}\z/i)

    digest.base64digest == checksum
  end

  def recipient(address)
    address.match?(RegexHelper::WHATSAPP_BSUID_REGEX) ? { recipient: address } : { to: address }
  end

  def archive(capture)
    return {} unless capture

    settings = CloudVoice.capture(@channel.inbox)
    { recording: settings, transcription: settings }
  end

  def post(path, body)
    request(:post, "#{@number}/#{path}", body: body.to_json)
  end

  def request(method, path, headers: @channel.api_headers, **options)
    response = HTTParty.public_send(method, "#{@base}/#{path}", headers: headers, timeout: 8, follow_redirects: false, **options)
    data = response.parsed_response
    return data if response.success? && data.is_a?(Hash) && !data['error'] && data['success'] != false

    code = data.dig('error', 'code') if data.is_a?(Hash)
    raise CloudVoice::ProviderError, code.to_i.to_s
  rescue Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, JSON::ParserError
    raise CloudVoice::ProviderError
  end
end
