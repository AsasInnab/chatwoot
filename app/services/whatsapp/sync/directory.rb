class Whatsapp::Sync::Directory
  class IdentityConflict < StandardError; end

  def initialize(inbox)
    @inbox = inbox
    @normalizer = Whatsapp::PhoneNumberNormalizationService.new(inbox)
  end

  # Run under the inbox lock. The same contact may appear under a number and
  # a business-scoped ID. Never merge unrelated records automatically.
  def resolve(data, change: nil)
    ids = identifiers(data)
    return if ids.empty?

    links = @inbox.contact_inboxes.where(source_id: ids).index_by(&:source_id)
    phone = ids.first.match?(/\A\d+\z/) ? "+#{ids.first}" : nil
    contact = existing_contact(links, phone)
    return if !contact && change&.fetch('action') == 'remove'

    contact ||= create_contact(phone, ids.first)
    sync_name(contact, data, change) if change
    (ids - links.keys).each do |id|
      links[id] = ContactInbox.create!(inbox: @inbox, contact: contact, source_id: id)
    end
    links.fetch(ids.first)
  end

  private

  def identifiers(data)
    phone = data['phone_number'].to_s.delete_prefix('+')
    phone = nil unless phone.match?(/\A[1-9]\d{4,14}\z/)
    phone = @normalizer.normalize_and_find_contact_by_provider(phone, :cloud) if phone
    aliases = data.values_at('parent_user_id', 'user_id').select { |id| RegexHelper::WHATSAPP_BSUID_REGEX.match?(id.to_s) }
    [phone, *aliases].compact.uniq
  end

  def existing_contact(links, phone)
    ids = links.values.map(&:contact_id).uniq
    raise IdentityConflict if ids.size > 1
    return @inbox.account.contacts.lock.find(ids.first) if ids.any?
    return unless phone

    matches = @inbox.account.contacts.where(phone_number: phone).lock.limit(2).to_a
    raise IdentityConflict if matches.size > 1

    matches.first
  end

  def create_contact(phone, identifier)
    row = { account_id: @inbox.account_id, name: phone || identifier, phone_number: phone,
            contact_type: :lead, additional_attributes: { 'whatsapp_sync_inbox' => @inbox.id } }
    id = Contact.insert_all!([row], returning: %w[id]).rows.first.first
    Contact.find(id)
  end

  # Never erase contacts on a phone address book deletion or overwrite a CRM edit.
  def sync_name(contact, data, change)
    info = contact.additional_attributes.to_h
    key = "whatsapp_address_book_#{@inbox.id}"
    previous = info.fetch(key, {})
    timestamp = change.dig('metadata', 'timestamp').to_i
    return if previous['timestamp'].to_i > timestamp

    removed = change['action'] == 'remove'
    name = (data['full_name'].presence || data['first_name'].presence || data['username']).to_s.delete("\u0000").strip.first(255)
    attributes = { updated_at: Time.current }
    stored = previous['managed_name']
    if !removed && name.present? && editable?(contact, stored)
      attributes[:name] = name
      stored = name
    end
    state = { 'timestamp' => timestamp, 'removed' => removed, 'managed_name' => stored }
    contact.update_columns(attributes.merge(additional_attributes: info.merge(key => state)))
  end

  def editable?(contact, stored)
    contact.name.blank? || [stored, contact.phone_number, contact.phone_number.to_s.delete_prefix('+')].include?(contact.name) ||
      RegexHelper::WHATSAPP_BSUID_REGEX.match?(contact.name)
  end
end
