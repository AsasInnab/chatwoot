class LinkWhatsappCallingInboxes < ActiveRecord::Migration[8.0]
  def change
    add_reference :inboxes, :calling_inbox, type: :integer, index: { unique: true },
                                           foreign_key: { to_table: :inboxes, on_delete: :nullify }
    add_reference :inboxes, :calling_notifier, type: :integer, index: false,
                                              foreign_key: { to_table: :users, on_delete: :nullify }
    add_column :inboxes, :calling_template_id, :string
  end
end
