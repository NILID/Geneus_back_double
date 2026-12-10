# frozen_string_literal: true

module AdminDigest
  class Builder
    def self.call(now: Time.current)
      new(now: now).call
    end

    def initialize(now: Time.current)
      @now = now
      @today = now.in_time_zone.to_date
      @from = @now - LOOKBACK
    end

    def call
      audits = load_audits
      audits_by_type = audits.group_by(&:auditable_type)
      emails_by_user_id = emails_by_user_id_for(audits)
      people_by_id, photos_by_id, tags_by_id, facts_by_id = load_records(audits_by_type)

      birthdays = birthday_items
      person_audits = Array(audits_by_type['Person'])
      new_people = person_create_items(person_audits, people_by_id, emails_by_user_id)
      updated_people = person_update_items(person_audits, people_by_id, emails_by_user_id)
      photos = photo_items(Array(audits_by_type['GalleryPhoto']), photos_by_id, emails_by_user_id)
      photo_tags = photo_tag_items(Array(audits_by_type['GalleryPhotoPersonTag']), tags_by_id)
      facts = fact_items(Array(audits_by_type['PersonFact']), facts_by_id, emails_by_user_id)

      Payload.new(
        period: Period.new(from: @from, to: @now),
        generated_at: @now,
        frontend_base: Geneus::AppUrls.frontend_base,
        birthdays: birthdays,
        new_people: new_people,
        updated_people: updated_people,
        photos: photos,
        photo_tags: photo_tags,
        facts: facts,
        counts: Counts.new(
          birthdays: birthdays.size,
          new_people: new_people.size,
          updated_people: updated_people.size,
          photos: photos.size,
          photo_tags: photo_tags.size,
          facts: facts.size
        )
      )
    end

    private

    def load_audits
      Audited::Audit
        .where(auditable_type: AUDITABLE_TYPES)
        .where(action: %w[create update])
        .where('audits.created_at >= ?', @from)
        .where('audits.created_at <= ?', @now)
        .order(created_at: :desc)
        .to_a
    end

    def emails_by_user_id_for(audits)
      ids = audits.map(&:user_id).compact.uniq
      User.where(id: ids).pluck(:id, :email).to_h
    end

    def load_records(audits_by_type)
      people = Person
               .where(id: ids_for(audits_by_type, 'Person'))
               .includes(avatar_attachment: :blob, avatar_thumbnail_attachment: :blob)
               .index_by(&:id)
      photos = GalleryPhoto
               .where(id: ids_for(audits_by_type, 'GalleryPhoto'))
               .includes(image_attachment: :blob, thumbnail_attachment: :blob)
               .index_by(&:id)
      tags = GalleryPhotoPersonTag
             .where(id: ids_for(audits_by_type, 'GalleryPhotoPersonTag'))
             .includes(:person, gallery_photo: { image_attachment: :blob, thumbnail_attachment: :blob })
             .index_by(&:id)
      facts = PersonFact
              .where(id: ids_for(audits_by_type, 'PersonFact'))
              .includes(:person)
              .index_by(&:id)

      [people, photos, tags, facts]
    end

    def ids_for(audits_by_type, type)
      Array(audits_by_type[type]).map(&:auditable_id).uniq
    end

    def birthday_items
      until_date = @today >> 1
      days_future = (until_date - @today).to_i
      rows = PersonUpcomingBirthdays.call(
        reference_date: @today,
        days_past: 0,
        days_future: days_future,
        living_only: true
      )
      rows.map do |row|
        BirthdayItem.new(
          person: row.person,
          name: Format.person_name(row.person),
          days_offset: row.days_offset,
          occurrence_date: row.occurrence_date,
          age: row.age,
          death_date_unknown: row.death_date_unknown,
          url: Geneus::AppUrls.person_url(row.person),
          avatar_url: Geneus::BlobPublicPath.absolute_url(row.person.avatar),
          avatar_thumbnail_url: Geneus::BlobPublicPath.absolute_url(row.person.avatar_thumbnail)
        )
      end
    end

    def person_create_items(audits, people_by_id, emails_by_user_id)
      audits.filter_map do |audit|
        next unless audit.auditable_type == 'Person' && audit.action == 'create'

        person = people_by_id[audit.auditable_id]
        next if person.blank?

        PersonCreateItem.new(
          person: person,
          name: Format.person_name(person),
          occurred_at: audit.created_at,
          url: Geneus::AppUrls.person_url(person),
          avatar_url: Geneus::BlobPublicPath.absolute_url(person.avatar),
          avatar_thumbnail_url: Geneus::BlobPublicPath.absolute_url(person.avatar_thumbnail),
          actor_email: emails_by_user_id[audit.user_id]
        )
      end
    end

    def person_update_items(audits, people_by_id, emails_by_user_id)
      audits.filter_map do |audit|
        next unless audit.auditable_type == 'Person' && audit.action == 'update'

        person = people_by_id[audit.auditable_id]
        next if person.blank?

        changes = Format.person_changes(audit.audited_changes)
        next if changes.blank?

        PersonUpdateItem.new(
          person: person,
          name: Format.person_name(person),
          occurred_at: audit.created_at,
          url: Geneus::AppUrls.person_url(person),
          avatar_url: Geneus::BlobPublicPath.absolute_url(person.avatar),
          avatar_thumbnail_url: Geneus::BlobPublicPath.absolute_url(person.avatar_thumbnail),
          actor_email: emails_by_user_id[audit.user_id],
          changes: changes
        )
      end
    end

    def photo_items(audits, photos_by_id, emails_by_user_id)
      audits.filter_map do |audit|
        next unless audit.auditable_type == 'GalleryPhoto' && audit.action == 'create'

        photo = photos_by_id[audit.auditable_id]
        next if photo.blank?

        PhotoItem.new(
          photo: photo,
          caption: Format.photo_caption(photo),
          occurred_at: audit.created_at,
          url: Geneus::AppUrls.media_url(photo),
          image_url: Geneus::BlobPublicPath.absolute_url(photo.image),
          thumbnail_url: Geneus::BlobPublicPath.absolute_url(photo.thumbnail),
          actor_email: emails_by_user_id[audit.user_id],
          action: audit.action
        )
      end
    end

    def photo_tag_items(audits, tags_by_id)
      grouped = {}

      audits.each do |audit|
        next unless audit.auditable_type == 'GalleryPhotoPersonTag' && audit.action == 'create'

        tag = tags_by_id[audit.auditable_id]
        next if tag.blank?

        person = tag.person
        photo = tag.gallery_photo
        next if person.blank? || photo.blank?

        bucket = grouped[photo.id] ||= { photo: photo, people: {} }
        bucket[:people][person.id] ||= PhotoTagPerson.new(
          name: Format.person_name(person),
          url: Geneus::AppUrls.person_url(person)
        )
      end

      grouped.values.map do |bucket|
        photo = bucket[:photo]
        people = bucket[:people].values.sort_by { |item| item.name.to_s.downcase }
        PhotoTagItem.new(
          photo_caption: Format.photo_caption(photo),
          photo_url: Geneus::AppUrls.media_url(photo),
          image_url: Geneus::BlobPublicPath.absolute_url(photo.image),
          thumbnail_url: Geneus::BlobPublicPath.absolute_url(photo.thumbnail),
          people: people
        )
      end
    end

    def fact_items(audits, facts_by_id, emails_by_user_id)
      audits.filter_map do |audit|
        next unless audit.auditable_type == 'PersonFact'
        next unless %w[create update].include?(audit.action)

        fact = facts_by_id[audit.auditable_id]
        next if fact.blank?

        person = fact.person
        next if person.blank?

        FactItem.new(
          person_name: Format.person_name(person),
          body: fact.body.to_s.strip.truncate(400),
          occurred_at: audit.created_at,
          url: Geneus::AppUrls.person_facts_url(person),
          actor_email: emails_by_user_id[audit.user_id],
          action: audit.action
        )
      end
    end
  end
end
