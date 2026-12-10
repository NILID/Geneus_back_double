# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Api::V1::GalleryPhotos', type: :request do
  let(:user) { create(:user) }
  let(:editor) { create(:user, :moderator) }
  let(:other_user) { create(:user) }
  let!(:tag_person) { create(:person, first_name: 'Tagged', last_name: 'One', gender: 'female') }

  def bearer_token(for_user = editor)
    Warden::JWTAuth::UserEncoder.new.call(for_user, :user, nil).first
  end

  describe 'GET /api/v1/gallery_photos' do
    it 'returns 401 without token' do
      get api_v1_gallery_photos_path
      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns paginated photos with image_url, uploader and meta' do
      mine = create(:gallery_photo, user: user, caption: 'A')
      theirs = create(:gallery_photo, user: other_user, caption: 'B')
      get api_v1_gallery_photos_path, headers: { 'Authorization' => "Bearer #{bearer_token}" }

      expect(response).to have_http_status(:ok)
      json = JSON.parse(response.body)
      ids = json['gallery_photos'].map { |h| h['id'] }
      expect(ids).to contain_exactly(mine.id, theirs.id)
      mine_json = json['gallery_photos'].find { |h| h['id'] == mine.id }
      expect(mine_json['caption']).to eq('A')
      expect(mine_json['user_id']).to eq(user.id)
      expect(mine_json['uploaded_by_email']).to eq(user.email)
      expect(mine_json['image_url']).to be_present
      expect(mine_json['tagged_people']).to eq([])
      expect(mine_json['comments_count']).to eq(0)
      expect(json['meta']).to include(
        'page' => 1,
        'per_page' => 10,
        'total_count' => 2,
        'total_pages' => 1,
        'taken_years' => [],
        'has_photos_without_taken_year' => true
      )
    end

    it 'filters by taken_year and exposes distinct years in meta' do
      y1990 = create(:gallery_photo, user: user, taken_year: 1990)
      y2005 = create(:gallery_photo, user: user, taken_year: 2005)
      create(:gallery_photo, user: user, taken_year: nil)

      get api_v1_gallery_photos_path,
          params: { taken_year: 1990 },
          headers: { 'Authorization' => "Bearer #{bearer_token}" }

      expect(response).to have_http_status(:ok)
      json = JSON.parse(response.body)
      expect(json['gallery_photos'].map { |h| h['id'] }).to eq([y1990.id])
      expect(json['meta']['taken_years']).to eq([2005, 1990])
      expect(json['meta']['has_photos_without_taken_year']).to be(true)

      get api_v1_gallery_photos_path,
          params: { taken_year: 'none' },
          headers: { 'Authorization' => "Bearer #{bearer_token}" }

      json = JSON.parse(response.body)
      expect(json['gallery_photos'].map { |h| h['id'] }).not_to include(y1990.id, y2005.id)
      expect(json['gallery_photos'].length).to eq(1)
    end

    it 'returns a single page when per_page is set' do
      3.times { |i| create(:gallery_photo, user: user, caption: "P#{i}") }
      get api_v1_gallery_photos_path,
          params: { page: 2, per_page: 2 },
          headers: { 'Authorization' => "Bearer #{bearer_token}" }

      expect(response).to have_http_status(:ok)
      json = JSON.parse(response.body)
      expect(json['gallery_photos'].length).to eq(1)
      expect(json['meta']).to include(
        'page' => 2,
        'per_page' => 2,
        'total_count' => 3,
        'total_pages' => 2
      )
    end
  end

  describe 'GET /api/v1/gallery_photos/:id' do
    it 'returns 401 without token' do
      photo = create(:gallery_photo, user: user)
      get api_v1_gallery_photo_path(photo)
      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns one photo with image_url and tags' do
      photo = create(:gallery_photo, user: user, caption: 'Solo')
      photo.gallery_photo_person_tags.create!(person: tag_person)
      get api_v1_gallery_photo_path(photo), headers: { 'Authorization' => "Bearer #{bearer_token}" }

      expect(response).to have_http_status(:ok)
      json = JSON.parse(response.body)
      gp = json['gallery_photo']
      expect(gp['id']).to eq(photo.id)
      expect(gp['caption']).to eq('Solo')
      expect(gp['user_id']).to eq(user.id)
      expect(gp['image_url']).to be_present
      expect(gp['tagged_people'].map { |h| h['id'] }).to eq([tag_person.id])
    end

    it 'returns 404 for a missing photo' do
      get api_v1_gallery_photo_path(id: 9_999_999), headers: { 'Authorization' => "Bearer #{bearer_token}" }
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'POST /api/v1/gallery_photos' do
    it 'returns 401 without token' do
      png = Rack::Test::UploadedFile.new(
        Rails.root.join('spec/fixtures/files/1x1.png'),
        'image/png'
      )
      post api_v1_gallery_photos_path, params: { gallery_photo: { image: png } }
      expect(response).to have_http_status(:unauthorized)
    end

    it 'creates a photo with caption' do
      png = Rack::Test::UploadedFile.new(
        Rails.root.join('spec/fixtures/files/1x1.png'),
        'image/png'
      )
      expect do
        post api_v1_gallery_photos_path,
             params: { gallery_photo: { caption: 'Vacation', image: png } },
             headers: { 'Authorization' => "Bearer #{bearer_token}" }
      end.to change(GalleryPhoto, :count).by(1)

      expect(response).to have_http_status(:created)
      json = JSON.parse(response.body)
      expect(json['gallery_photo']['caption']).to eq('Vacation')
      expect(json['gallery_photo']['user_id']).to eq(editor.id)
      expect(json['gallery_photo']['uploaded_by_email']).to eq(editor.email)
      expect(json['gallery_photo']['image_url']).to be_present
    end

    it 'returns 403 when a regular user tries to upload a photo' do
      png = Rack::Test::UploadedFile.new(
        Rails.root.join('spec/fixtures/files/1x1.png'),
        'image/png'
      )
      expect do
        post api_v1_gallery_photos_path,
             params: { gallery_photo: { image: png } },
             headers: { 'Authorization' => "Bearer #{bearer_token(user)}" }
      end.not_to change(GalleryPhoto, :count)

      expect(response).to have_http_status(:forbidden)
    end

    it 'returns thumbnail and preview urls after upload' do
      png = Rack::Test::UploadedFile.new(
        Rails.root.join('spec/fixtures/files/1x1.png'),
        'image/png'
      )

      post api_v1_gallery_photos_path,
           params: { gallery_photo: { image: png } },
           headers: { 'Authorization' => "Bearer #{bearer_token(editor)}" }

      expect(response).to have_http_status(:created)
      json = JSON.parse(response.body)
      expect(json['gallery_photo']['thumbnail_url']).to be_present
      expect(json['gallery_photo']['preview_url']).to be_present
    end

    it 'creates a photo with taken_year' do
      png = Rack::Test::UploadedFile.new(
        Rails.root.join('spec/fixtures/files/1x1.png'),
        'image/png'
      )
      post api_v1_gallery_photos_path,
           params: { gallery_photo: { image: png, taken_year: 1985 } },
           headers: { 'Authorization' => "Bearer #{bearer_token}" }

      expect(response).to have_http_status(:created)
      json = JSON.parse(response.body)
      expect(json['gallery_photo']['taken_year']).to eq(1985)
      expect(GalleryPhoto.last.taken_year).to eq(1985)
    end

    it 'returns 422 for taken_year out of range' do
      png = Rack::Test::UploadedFile.new(
        Rails.root.join('spec/fixtures/files/1x1.png'),
        'image/png'
      )
      post api_v1_gallery_photos_path,
           params: { gallery_photo: { image: png, taken_year: 1700 } },
           headers: { 'Authorization' => "Bearer #{bearer_token}" }

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'creates with person_ids' do
      png = Rack::Test::UploadedFile.new(
        Rails.root.join('spec/fixtures/files/1x1.png'),
        'image/png'
      )
      post api_v1_gallery_photos_path,
           params: { gallery_photo: { caption: 'With tags', image: png, person_ids: [tag_person.id] } },
           headers: { 'Authorization' => "Bearer #{bearer_token}" }

      expect(response).to have_http_status(:created)
      json = JSON.parse(response.body)
      expect(json['gallery_photo']['tagged_people'].length).to eq(1)
      expect(json['gallery_photo']['tagged_people'][0]['id']).to eq(tag_person.id)
      expect(GalleryPhoto.last.tagged_people).to include(tag_person)
    end

    it 'returns 422 without file' do
      post api_v1_gallery_photos_path,
           params: { gallery_photo: { caption: 'Only text' } },
           headers: { 'Authorization' => "Bearer #{bearer_token}" },
           as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe 'PATCH /api/v1/gallery_photos/:id' do
    it 'returns 401 without token' do
      photo = create(:gallery_photo, user: user)
      patch api_v1_gallery_photo_path(photo), params: { gallery_photo: { caption: 'X' } }, as: :json
      expect(response).to have_http_status(:unauthorized)
    end

    it 'updates caption for own photo' do
      photo = create(:gallery_photo, user: editor, caption: 'Old')
      patch api_v1_gallery_photo_path(photo),
            params: { gallery_photo: { caption: 'New title' } },
            headers: { 'Authorization' => "Bearer #{bearer_token}" },
            as: :json

      expect(response).to have_http_status(:ok)
      expect(photo.reload.caption).to eq('New title')
      json = JSON.parse(response.body)
      expect(json['gallery_photo']['caption']).to eq('New title')
    end

    it 'clears caption when sent blank' do
      photo = create(:gallery_photo, user: editor, caption: 'Old')
      patch api_v1_gallery_photo_path(photo),
            params: { gallery_photo: { caption: '' } },
            headers: { 'Authorization' => "Bearer #{bearer_token}" },
            as: :json

      expect(response).to have_http_status(:ok)
      expect(photo.reload.caption).to be_nil
    end

    it 'allows a moderator to update another user photo' do
      photo = create(:gallery_photo, user: other_user)
      patch api_v1_gallery_photo_path(photo),
            params: { gallery_photo: { caption: 'Moderated' } },
            headers: { 'Authorization' => "Bearer #{bearer_token}" },
            as: :json

      expect(response).to have_http_status(:ok)
      expect(photo.reload.caption).to eq('Moderated')
    end

    it 'returns 403 when a regular user tries to update a photo' do
      photo = create(:gallery_photo, user: editor, caption: 'Old')
      patch api_v1_gallery_photo_path(photo),
            params: { gallery_photo: { caption: 'Hack' } },
            headers: { 'Authorization' => "Bearer #{bearer_token(user)}" },
            as: :json

      expect(response).to have_http_status(:forbidden)
      expect(photo.reload.caption).to eq('Old')
    end

    it 'replaces image for own photo' do
      photo = create(:gallery_photo, user: editor)
      png = Rack::Test::UploadedFile.new(
        Rails.root.join('spec/fixtures/files/1x1.png'),
        'image/png'
      )
      patch api_v1_gallery_photo_path(photo),
            params: { gallery_photo: { image: png } },
            headers: { 'Authorization' => "Bearer #{bearer_token}" }

      expect(response).to have_http_status(:ok)
      expect(photo.reload.image).to be_attached
    end

    it 'updates person_ids for own photo' do
      photo = create(:gallery_photo, user: editor)
      patch api_v1_gallery_photo_path(photo),
            params: { gallery_photo: { person_ids: [tag_person.id] } },
            headers: { 'Authorization' => "Bearer #{bearer_token}" },
            as: :json

      expect(response).to have_http_status(:ok)
      expect(photo.reload.tagged_people).to contain_exactly(tag_person)
      json = JSON.parse(response.body)
      expect(json['gallery_photo']['tagged_people'].map { |h| h['id'] }).to eq([tag_person.id])
    end

    it 'updates person_tags with region coordinates' do
      photo = create(:gallery_photo, user: editor)
      patch api_v1_gallery_photo_path(photo),
            params: {
              gallery_photo: {
                person_tags: [
                  {
                    person_id: tag_person.id,
                    region_x: 0.1,
                    region_y: 0.2,
                    region_width: 0.3,
                    region_height: 0.4
                  }
                ]
              }
            },
            headers: { 'Authorization' => "Bearer #{bearer_token}" },
            as: :json

      expect(response).to have_http_status(:ok)
      tag = photo.reload.gallery_photo_person_tags.find_by!(person_id: tag_person.id)
      expect(tag.region_x.to_f).to be_within(0.0001).of(0.1)
      expect(tag.region_y.to_f).to be_within(0.0001).of(0.2)
      expect(tag.region_width.to_f).to be_within(0.0001).of(0.3)
      expect(tag.region_height.to_f).to be_within(0.0001).of(0.4)
      json = JSON.parse(response.body)
      region = json['gallery_photo']['tagged_people'][0]['region']
      expect(region).to include('x' => 0.1, 'y' => 0.2, 'width' => 0.3, 'height' => 0.4)
    end

    it 'returns 422 for invalid region coordinates' do
      photo = create(:gallery_photo, user: editor)
      patch api_v1_gallery_photo_path(photo),
            params: {
              gallery_photo: {
                person_tags: [
                  { person_id: tag_person.id, region_x: 0.9, region_y: 0.9, region_width: 0.5, region_height: 0.5 }
                ]
              }
            },
            headers: { 'Authorization' => "Bearer #{bearer_token}" },
            as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'updates taken_year for own photo' do
      photo = create(:gallery_photo, user: editor)
      patch api_v1_gallery_photo_path(photo),
            params: { gallery_photo: { taken_year: 1998 } },
            headers: { 'Authorization' => "Bearer #{bearer_token}" },
            as: :json

      expect(response).to have_http_status(:ok)
      expect(photo.reload.taken_year).to eq(1998)
      json = JSON.parse(response.body)
      expect(json['gallery_photo']['taken_year']).to eq(1998)
    end

    it 'clears taken_year when sent blank' do
      photo = create(:gallery_photo, user: editor, taken_year: 2000)
      patch api_v1_gallery_photo_path(photo),
            params: { gallery_photo: { taken_year: '' } },
            headers: { 'Authorization' => "Bearer #{bearer_token}" },
            as: :json

      expect(response).to have_http_status(:ok)
      expect(photo.reload.taken_year).to be_nil
    end
  end

  describe 'DELETE /api/v1/gallery_photos/:id' do
    it 'returns 401 without token' do
      photo = create(:gallery_photo, user: user)
      delete api_v1_gallery_photo_path(photo)
      expect(response).to have_http_status(:unauthorized)
    end

    it 'deletes own photo' do
      photo = create(:gallery_photo, user: editor)
      expect do
        delete api_v1_gallery_photo_path(photo),
               headers: { 'Authorization' => "Bearer #{bearer_token}" }
      end.to change(GalleryPhoto, :count).by(-1)
      expect(response).to have_http_status(:no_content)
    end

    it 'allows a moderator to delete another user photo' do
      photo = create(:gallery_photo, user: other_user)
      expect do
        delete api_v1_gallery_photo_path(photo),
               headers: { 'Authorization' => "Bearer #{bearer_token}" }
      end.to change(GalleryPhoto, :count).by(-1)
      expect(response).to have_http_status(:no_content)
    end

    it 'returns 403 when a regular user tries to delete a photo' do
      photo = create(:gallery_photo, user: editor)
      expect do
        delete api_v1_gallery_photo_path(photo),
               headers: { 'Authorization' => "Bearer #{bearer_token(user)}" }
      end.not_to change(GalleryPhoto, :count)
      expect(response).to have_http_status(:forbidden)
    end
  end
end
