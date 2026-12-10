# frozen_string_literal: true

require 'rails_helper'

RSpec.describe GalleryPhotoImageDerivatives do
  subject(:derivatives) { described_class.new(photo) }

  let(:photo) { create(:gallery_photo) }

  describe '#generate_missing!' do
    it 'attaches thumbnail and preview' do
      derivatives.generate_missing!

      expect(photo.reload.thumbnail).to be_attached
      expect(photo.reload.preview).to be_attached
      expect(photo.thumbnail.blob.content_type).to eq('image/png')
      expect(photo.preview.blob.content_type).to eq('image/png')
    end

    it 'does not regenerate already attached derivatives' do
      derivatives.generate_missing!
      thumbnail_blob_id = photo.reload.thumbnail.blob.id
      preview_blob_id = photo.reload.preview.blob.id

      derivatives.generate_missing!

      expect(photo.reload.thumbnail.blob.id).to eq(thumbnail_blob_id)
      expect(photo.reload.preview.blob.id).to eq(preview_blob_id)
    end
  end

  describe '#regenerate!' do
    it 'replaces existing derivatives' do
      derivatives.generate_missing!
      thumbnail_blob_id = photo.reload.thumbnail.blob.id
      preview_blob_id = photo.reload.preview.blob.id

      derivatives.regenerate!

      expect(photo.reload.thumbnail.blob.id).not_to eq(thumbnail_blob_id)
      expect(photo.reload.preview.blob.id).not_to eq(preview_blob_id)
    end
  end
end
