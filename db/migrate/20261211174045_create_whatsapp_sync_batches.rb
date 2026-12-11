class CreateWhatsappSyncBatches < ActiveRecord::Migration[8.0]
  def change
    create_table :whatsapp_sync_batches do |t|
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }
      t.string :fingerprint, null: false
      t.string :field, null: false
      t.jsonb :payload
      t.jsonb :result, null: false, default: {}
      t.datetime :completed_at
      t.timestamps
      t.index [:inbox_id, :fingerprint], unique: true
    end
  end
end
