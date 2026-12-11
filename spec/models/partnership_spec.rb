require 'rails_helper'

RSpec.describe Partnership, type: :model do

  let(:partnership) { build(:partnership) }

  it 'must be valid' do
    expect(partnership.valid?).to be true
    expect(partnership.errors).to be_empty
  end

  it 'must have person' do
    partnership.person = nil
    expect(partnership.valid?).to be false
    expect(partnership.errors[:person]).not_to be_empty
  end

  it 'must have partner' do
    partnership.partner = nil
    expect(partnership.valid?).to be false
    expect(partnership.errors[:partner]).not_to be_empty
  end

  it 'cannot be in partnership with himself' do
    partnership.partner = partnership.person
    expect(partnership.valid?).to be false
    expect(partnership.errors[:base]).not_to be_empty
  end

  it 'rejects a marriage date later than today' do
    partnership.date_started = Date.current + 1.day

    expect(partnership.valid?).to be false
    expect(partnership.errors[:date_started]).not_to be_empty
  end

  it 'rejects a marriage date earlier than the person birth date' do
    partnership.date_started = Date.new(2019, 1, 1)
    partnership.person.date_of_birth = Date.new(2020, 1, 1)

    expect(partnership.valid?).to be false
    expect(partnership.errors[:date_started]).not_to be_empty
  end

  it 'rejects a marriage date earlier than the partner birth date' do
    partnership.date_started = Date.new(2019, 1, 1)
    partnership.partner.date_of_birth = Date.new(2020, 1, 1)

    expect(partnership.valid?).to be false
    expect(partnership.errors[:date_started]).not_to be_empty
  end

  describe 'inverse partnership' do
    let(:person) { create(:person) }
    let(:partner) { create(:person) }
    let!(:partnership) do
      create(:partnership, person: person, partner: partner, date_started: Date.new(2010, 5, 1))
    end
    let(:inverse) { Partnership.find_by!(person_id: partner.id, partner_id: person.id) }

    it 'copies date_started when created' do
      expect(inverse.date_started).to eq(Date.new(2010, 5, 1))
    end

    it 'synchronizes date_started when updated' do
      partnership.update!(date_started: Date.new(2012, 8, 4))

      expect(inverse.reload.date_started).to eq(Date.new(2012, 8, 4))
    end
  end
end
