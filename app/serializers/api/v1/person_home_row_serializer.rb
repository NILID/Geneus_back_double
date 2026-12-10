# frozen_string_literal: true

module Api
  module V1
    class PersonHomeRowSerializer
      def initialize(person, request: nil)
        @person = person
        @request = request
      end

      def as_json
        {
          id: @person.id,
          chart_external_id: @person.chart_external_id,
          first_name: @person.first_name,
          last_name: @person.last_name,
          avatar_url: avatar_url,
          avatar_thumbnail_url: avatar_thumbnail_url,
          updated_at: @person.updated_at.iso8601
        }
      end

      private

      def avatar_url
        Geneus::BlobPublicPath.url(@person.avatar, request: @request)
      end

      def avatar_thumbnail_url
        Geneus::BlobPublicPath.url(@person.avatar_thumbnail, request: @request)
      end
    end
  end
end
