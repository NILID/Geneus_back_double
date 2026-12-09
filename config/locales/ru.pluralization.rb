# frozen_string_literal: true

{
  ru: {
    i18n: {
      plural: {
        rule: lambda do |count|
          mod10 = count % 10
          mod100 = count % 100
          if mod10 == 1 && mod100 != 11
            :one
          elsif mod10.between?(2, 4) && (mod100 < 10 || mod100 >= 20)
            :few
          else
            :many
          end
        end
      }
    }
  }
}
