# frozen_string_literal: true

namespace :geneus do
  desc 'Generate missing thumbnails and previews for existing gallery photos'
  task generate_gallery_derivatives: :environment do
    processed = 0
    generated = 0
    failed = 0

    GalleryPhoto.with_attached_image.find_each do |photo|
      processed += 1
      missing = !photo.thumbnail.attached? || !photo.preview.attached?

      begin
        GalleryPhotoImageDerivatives.new(photo).generate_missing!
        generated += 1 if missing
      rescue StandardError => e
        failed += 1
        warn "GalleryPhoto ##{photo.id}: #{e.class}: #{e.message}"
      end
    end

    puts "Gallery photos processed: #{processed}, derivatives generated: #{generated}, failed: #{failed}"
  end
end
