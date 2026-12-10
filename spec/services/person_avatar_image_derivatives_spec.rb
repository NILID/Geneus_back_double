# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PersonAvatarImageDerivatives do
  subject(:derivatives) { described_class.new(person) }

  let(:person) { create(:person) }

  before do
    person.avatar.attach(
      io: File.open(Rails.root.join('spec/fixtures/files/1x1.png')),
      filename: 'avatar.png',
      content_type: 'image/png'
    )
  end

  describe '#generate_missing!' do
    it 'attaches a 160x160 thumbnail' do
      derivatives.generate_missing!

      thumbnail = person.reload.avatar_thumbnail
      expect(thumbnail).to be_attached
      expect(thumbnail.blob.content_type).to eq('image/png')
      expect(MiniMagick::Image.read(thumbnail.download).dimensions).to eq([160, 160])
    end

    it 'does not regenerate an already attached thumbnail' do
      derivatives.generate_missing!
      thumbnail_blob_id = person.reload.avatar_thumbnail.blob.id

      derivatives.generate_missing!

      expect(person.reload.avatar_thumbnail.blob.id).to eq(thumbnail_blob_id)
    end
  end

  describe '#regenerate!' do
    it 'replaces an existing thumbnail' do
      derivatives.generate_missing!
      thumbnail_blob_id = person.reload.avatar_thumbnail.blob.id

      derivatives.regenerate!

      expect(person.reload.avatar_thumbnail.blob.id).not_to eq(thumbnail_blob_id)
    end
  end
end
