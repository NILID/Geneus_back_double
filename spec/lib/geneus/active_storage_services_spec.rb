# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Geneus::ActiveStorageServices do
  describe '.avatar' do
    it 'uses test service in test env' do
      expect(described_class.avatar).to eq(:test)
    end
  end

  describe '.gallery' do
    it 'uses test service in test env' do
      expect(described_class.gallery).to eq(:test)
    end
  end

  describe 'service resolution (development-like)' do
    it 'maps avatars and photos to separate local/yandex services' do
      allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new('development'))
      allow(Rails.application.credentials).to receive(:yandex_disk_token).and_return(nil)

      expect(described_class.avatar).to eq(:local_avatars)
      expect(described_class.gallery).to eq(:local_photos)

      allow(Rails.application.credentials).to receive(:yandex_disk_token).and_return('secret')
      expect(described_class.avatar).to eq(:yandex_disk_avatars)
      expect(described_class.gallery).to eq(:yandex_disk_photos)
    end
  end
end
