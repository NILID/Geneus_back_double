# frozen_string_literal: true

require 'rails_helper'

RSpec.describe DigestMailer, type: :mailer do
  it 'renders html and text parts with digest sections' do
    admin = create(:user, :admin, email: "digest-#{SecureRandom.hex(4)}@example.com")
    payload = AdminDigest::Builder.call
    mail = described_class.monthly(admin, payload)

    expect(mail.to).to eq([admin.email])
    expect(mail.subject).to include('Семейная хроника: дайджест')
    expect(mail.html_part.body.decoded).to include('Дайджест обновлений')
    expect(mail.html_part.body.decoded).to include('Дни рождения')
    expect(mail.html_part.body.decoded).not_to include('на ближайший месяц')
    expect(mail.html_part.body.decoded).not_to include('добавлены за месяц')
    expect(mail.text_part.body.decoded).to include('Семейная хроника — дайджест')
    expect(mail.text_part.body.decoded).not_to include('== Дни рождения ==')
  end

  it 'uses photo thumbnails in the gallery instead of full-size images' do
    admin = create(:user, :admin, email: "digest-#{SecureRandom.hex(4)}@example.com")
    now = Time.current
    photo = AdminDigest::PhotoItem.new(
      caption: 'Thumbnail photo',
      occurred_at: now,
      url: 'https://example.test/photos/1',
      image_url: 'https://example.test/full-size.jpg',
      thumbnail_url: 'https://example.test/thumbnail.jpg',
      actor_email: nil,
      action: 'create'
    )
    photo_tag = AdminDigest::PhotoTagItem.new(
      photo_caption: 'Tagged photo',
      photo_url: 'https://example.test/photos/2',
      image_url: 'https://example.test/tagged-full-size.jpg',
      thumbnail_url: 'https://example.test/tagged-thumbnail.jpg',
      people: []
    )
    payload = AdminDigest::Payload.new(
      period: AdminDigest::Period.new(from: now - 1.month, to: now),
      generated_at: now,
      frontend_base: 'https://example.test',
      birthdays: [],
      new_people: [],
      updated_people: [],
      photos: [photo],
      photo_tags: [photo_tag],
      facts: [],
      counts: AdminDigest::Counts.new(
        birthdays: 0,
        new_people: 0,
        updated_people: 0,
        photos: 1,
        photo_tags: 1,
        facts: 0
      )
    )

    html = described_class.monthly(admin, payload).html_part.body.decoded

    expect(html).to include('https://example.test/thumbnail.jpg')
    expect(html).to include('https://example.test/tagged-thumbnail.jpg')
    expect(html).not_to include('https://example.test/full-size.jpg')
    expect(html).not_to include('https://example.test/tagged-full-size.jpg')
  end

  it 'uses avatar thumbnails for people in the digest' do
    admin = create(:user, :admin, email: "digest-#{SecureRandom.hex(4)}@example.com")
    now = Time.current
    person = AdminDigest::PersonCreateItem.new(
      name: 'Thumbnail Person',
      occurred_at: now,
      url: 'https://example.test/people/1',
      avatar_url: 'https://example.test/avatar-full-size.jpg',
      avatar_thumbnail_url: 'https://example.test/avatar-thumbnail.jpg',
      actor_email: nil
    )
    payload = AdminDigest::Payload.new(
      period: AdminDigest::Period.new(from: now - 1.month, to: now),
      generated_at: now,
      frontend_base: 'https://example.test',
      birthdays: [],
      new_people: [person],
      updated_people: [],
      photos: [],
      photo_tags: [],
      facts: [],
      counts: AdminDigest::Counts.new(
        birthdays: 0,
        new_people: 1,
        updated_people: 0,
        photos: 0,
        photo_tags: 0,
        facts: 0
      )
    )

    html = described_class.monthly(admin, payload).html_part.body.decoded

    expect(html).to include('https://example.test/avatar-thumbnail.jpg')
    expect(html).not_to include('https://example.test/avatar-full-size.jpg')
  end

  it 'renders birthdays with unknown death dates as years since birth' do
    admin = create(:user, :admin, email: "digest-#{SecureRandom.hex(4)}@example.com")
    now = Time.current
    item = AdminDigest::BirthdayItem.new(
      person: create(
        :person,
        first_name: 'Unknown',
        last_name: 'Death',
        date_of_birth: Date.new(1926, 1, 1),
        date_of_death: nil,
        death_date_unknown: true
      ),
      name: 'Unknown Death',
      days_offset: 0,
      occurrence_date: Date.new(2026, 1, 1),
      age: 100,
      death_date_unknown: true,
      url: 'https://example.test/people/1',
      avatar_url: nil
    )
    payload = AdminDigest::Payload.new(
      period: AdminDigest::Period.new(from: now - 1.month, to: now),
      generated_at: now,
      frontend_base: 'https://example.test',
      birthdays: [item],
      new_people: [],
      updated_people: [],
      photos: [],
      photo_tags: [],
      facts: [],
      counts: AdminDigest::Counts.new(
        birthdays: 1,
        new_people: 0,
        updated_people: 0,
        photos: 0,
        photo_tags: 0,
        facts: 0
      )
    )

    mail = described_class.monthly(admin, payload)
    html = mail.html_part.body.decoded
    text = mail.text_part.body.decoded

    expect(html).to include('100 лет со дня рождения')
    expect(text).to include('100 лет со дня рождения')
    expect(html).not_to include('исполнится 100 лет')
    expect(text).not_to include('исполнится 100 лет')
  end

  it 'limits long digest sections and shows how many were left out' do
    admin = create(:user, :admin, email: "digest-#{SecureRandom.hex(4)}@example.com")
    now = Time.current
    new_people = (1..12).map do |index|
      AdminDigest::PersonCreateItem.new(
        name: format('Newcomer %02d', index),
        occurred_at: now,
        url: "https://example.test/people/#{index}",
        avatar_url: nil,
        actor_email: nil
      )
    end
    updated_people = (1..12).map do |index|
      AdminDigest::PersonUpdateItem.new(
        name: format('Changed %02d', index),
        occurred_at: now,
        url: "https://example.test/people/#{index}",
        avatar_url: nil,
        actor_email: nil,
        changes: [
          AdminDigest::FieldChange.new(label: 'Фамилия', old_value: 'Было', new_value: 'Стало')
        ]
      )
    end
    photos = (1..12).map do |index|
      AdminDigest::PhotoItem.new(
        caption: format('Snapshot %02d', index),
        occurred_at: now,
        url: "https://example.test/photos/#{index}",
        image_url: nil,
        actor_email: nil,
        action: 'create'
      )
    end
    facts = (1..12).map do |index|
      AdminDigest::FactItem.new(
        person_name: format('Fact Person %02d', index),
        body: format('Fact body %02d', index),
        occurred_at: now,
        url: "https://example.test/facts/#{index}",
        actor_email: nil,
        action: 'create'
      )
    end
    payload = AdminDigest::Payload.new(
      period: AdminDigest::Period.new(from: now - 1.month, to: now),
      generated_at: now,
      frontend_base: 'https://example.test',
      birthdays: [],
      new_people: new_people,
      updated_people: updated_people,
      photos: photos,
      photo_tags: [],
      facts: facts,
      counts: AdminDigest::Counts.new(
        birthdays: 0,
        new_people: new_people.size,
        updated_people: updated_people.size,
        photos: photos.size,
        photo_tags: 0,
        facts: facts.size
      )
    )

    mail = described_class.monthly(admin, payload)
    html = mail.html_part.body.decoded
    text = mail.text_part.body.decoded

    expect(html).to include('Newcomer 10')
    expect(html).not_to include('Newcomer 11')
    expect(text).to include('Newcomer 10')
    expect(text).not_to include('Newcomer 11')
    expect(html).to include('Changed 10')
    expect(html).not_to include('Changed 11')
    expect(text).to include('Changed 10')
    expect(text).not_to include('Changed 11')
    expect(html).to include('Snapshot 10')
    expect(html).not_to include('Snapshot 11')
    expect(text).to include('Snapshot 10')
    expect(text).not_to include('Snapshot 11')
    expect(html).to include('Fact body 10')
    expect(html).not_to include('Fact body 11')
    expect(text).to include('Fact body 10')
    expect(text).not_to include('Fact body 11')
    expect(html).to include('и ещё 2 персоны')
    expect(text).to include('и ещё 2 персоны')
    expect(html).to include('и ещё 2 изменения')
    expect(text).to include('и ещё 2 изменения')
    expect(html).to include('и ещё 2 фотографии')
    expect(text).to include('и ещё 2 фотографии')
    expect(html).to include('и ещё 2 факта')
    expect(text).to include('и ещё 2 факта')
  end

  it 'uses russian plural forms for the remaining counts' do
    expect(I18n.t('digest_mailer.more_people', count: 1, locale: :ru)).to eq('и ещё 1 персона')
    expect(I18n.t('digest_mailer.more_people', count: 2, locale: :ru)).to eq('и ещё 2 персоны')
    expect(I18n.t('digest_mailer.more_people', count: 11, locale: :ru)).to eq('и ещё 11 персон')
    expect(I18n.t('digest_mailer.more_people', count: 21, locale: :ru)).to eq('и ещё 21 персона')
    expect(I18n.t('digest_mailer.more_changes', count: 2, locale: :ru)).to eq('и ещё 2 изменения')
    expect(I18n.t('digest_mailer.more_changes', count: 5, locale: :ru)).to eq('и ещё 5 изменений')
    expect(I18n.t('digest_mailer.more_photos', count: 3, locale: :ru)).to eq('и ещё 3 фотографии')
    expect(I18n.t('digest_mailer.more_photos', count: 5, locale: :ru)).to eq('и ещё 5 фотографий')
    expect(I18n.t('digest_mailer.more_facts', count: 1, locale: :ru)).to eq('и ещё 1 факт')
    expect(I18n.t('digest_mailer.more_facts', count: 3, locale: :ru)).to eq('и ещё 3 факта')
    expect(I18n.t('digest_mailer.more_facts', count: 11, locale: :ru)).to eq('и ещё 11 фактов')
  end

  it 'does not render a caption placeholder when a photo has none' do
    admin = create(:user, :admin, email: "digest-#{SecureRandom.hex(4)}@example.com")
    Audited.store[:audited_user] = admin
    begin
      create(:gallery_photo, user: admin, caption: '')
    ensure
      Audited.store[:audited_user] = nil
    end

    mail = described_class.monthly(admin, AdminDigest::Builder.call)
    expect(mail.html_part.body.decoded).not_to include('Без подписи')
    expect(mail.text_part.body.decoded).not_to include('Без подписи')
  end
end
