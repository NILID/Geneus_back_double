# frozen_string_literal: true

namespace :geneus do
  desc 'Generate missing 160x160 thumbnails for existing person avatars'
  task generate_person_avatar_derivatives: :environment do
    processed = 0
    generated = 0
    failed = 0

    Person.with_attached_avatar.find_each do |person|
      processed += 1
      missing = !person.avatar_thumbnail.attached?

      begin
        PersonAvatarImageDerivatives.new(person).generate_missing!
        generated += 1 if missing
      rescue StandardError => e
        failed += 1
        warn "Person ##{person.id}: #{e.class}: #{e.message}"
      end
    end

    puts "People processed: #{processed}, avatar thumbnails generated: #{generated}, failed: #{failed}"
  end
end
