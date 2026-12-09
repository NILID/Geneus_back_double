# frozen_string_literal: true

class AddDeathDateUnknownToPeople < ActiveRecord::Migration[6.1]
  def change
    add_column :people, :death_date_unknown, :boolean, default: false, null: false
  end
end
