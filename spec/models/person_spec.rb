require 'rails_helper'

RSpec.describe Person, type: :model do

  let(:person) { build(:person) }

  it 'must have gender' do
    expect(person.valid?).to be true
    expect(person.errors).to be_empty
  end

  it 'must have gender' do
    person.gender = nil
    expect(person.valid?).to be false
    expect(person.errors[:gender]).not_to be_empty
  end

  it 'must have gender inclusion male/female' do
    person.gender = 'women'
    expect(person.valid?).to be false
    expect(person.errors[:gender]).not_to be_empty
  end

  it 'death must be after birth ' do
    person.date_of_birth = DateTime.now
    person.date_of_death = DateTime.now - 1.day
    expect(person.valid?).to be false
    expect(person.errors[:date_of_death]).not_to be_empty
    expect(person.errors[:date_of_birth]).not_to be_empty
  end

  it 'allows year-only death in the birth year even if the birth date is later that year' do
    person.date_of_birth = Date.new(1980, 12, 31)
    person.date_of_death = Date.new(1980, 1, 1)
    person.death_date_year_only = true
    expect(person).to be_valid
  end

  it 'allows year-only birth and death in the same year' do
    person.date_of_birth = Date.new(1980, 1, 1)
    person.date_of_death = Date.new(1980, 1, 1)
    person.birth_date_year_only = true
    person.death_date_year_only = true
    expect(person).to be_valid
  end

  it 'rejects a death year before the birth year in year-only mode' do
    person.date_of_birth = Date.new(1980, 1, 1)
    person.date_of_death = Date.new(1979, 1, 1)
    person.birth_date_year_only = true
    person.death_date_year_only = true
    expect(person).not_to be_valid
    expect(person.errors[:date_of_death]).not_to be_empty
    expect(person.errors[:date_of_birth]).not_to be_empty
  end

  it 'birth must be before current date ' do
    person.date_of_birth = DateTime.now + 1.day
    expect(person.valid?).to be false
    expect(person.errors[:date_of_birth]).not_to be_empty
  end

  it 'death must be before current date ' do
    person.date_of_death = DateTime.now + 1.day
    expect(person.valid?).to be false
    expect(person.errors[:date_of_death]).not_to be_empty
  end

  it 'requires at least a first name or a last name' do
    person.first_name = ''
    person.last_name = nil
    expect(person.valid?).to be false
    expect(person.errors.full_messages).to include('Укажите имя или фамилию')
  end

  it 'allows a person with only a last name' do
    person.first_name = ''
    person.last_name = 'Doe'
    expect(person).to be_valid
  end

  it 'clears birth_date_year_only when date_of_birth is blank' do
    p = build(:person, date_of_birth: nil, birth_date_year_only: true)
    expect(p).to be_valid
    expect(p.birth_date_year_only).to be false
  end

  it 'clears death_date_year_only when date_of_death is blank' do
    p = build(:person, date_of_death: nil, death_date_year_only: true)
    expect(p).to be_valid
    expect(p.death_date_year_only).to be false
  end

  it 'clears date_of_death and death_date_year_only when death date is unknown' do
    p = build(
      :person,
      date_of_death: Date.new(2000, 1, 1),
      death_date_year_only: true,
      death_date_unknown: true
    )
    expect(p).to be_valid
    expect(p.date_of_death).to be_nil
    expect(p.death_date_year_only).to be false
  end

  it 'exports death_date_unknown in family chart data' do
    person = create(:person, date_of_birth: Date.new(1900, 1, 1), date_of_death: nil)
    person.update!(death_date_unknown: true)

    expect(person.family_chart_data['death_date_unknown']).to be true
  end

  describe 'birth date and parents' do
    let(:parent) do
      create(
        :person,
        first_name: 'Parent',
        gender: 'male',
        date_of_birth: Date.new(1980, 1, 1)
      )
    end

    it 'rejects a child born before the parent' do
      child = build(:person, date_of_birth: Date.new(1970, 1, 1))
      child.parentship = Parentship.new(father: parent)

      expect(child).not_to be_valid
      expect(child.errors[:date_of_birth]).not_to be_empty
    end

    it 'allows a child born after the parent' do
      child = build(:person, date_of_birth: Date.new(1990, 1, 1))
      child.parentship = Parentship.new(father: parent)

      expect(child).to be_valid
    end

    it 'compares years when the parent birth date is year-only' do
      parent.update!(date_of_birth: Date.new(1980, 1, 1), birth_date_year_only: true)

      same_year = build(:person, date_of_birth: Date.new(1980, 1, 1), birth_date_year_only: true)
      same_year.parentship = Parentship.new(father: parent)
      expect(same_year).to be_valid

      earlier_year = build(:person, date_of_birth: Date.new(1979, 1, 1), birth_date_year_only: true)
      earlier_year.parentship = Parentship.new(father: parent)
      expect(earlier_year).not_to be_valid
    end

    it 'rejects changing an existing child birth date to before the parent' do
      child = create(:person, date_of_birth: Date.new(1990, 1, 1))
      child.parentship.update!(father: parent)

      child.date_of_birth = Date.new(1970, 1, 1)

      expect(child).not_to be_valid
      expect(child.errors[:date_of_birth]).not_to be_empty
    end

    it 'rejects changing a parent birth date to after the child' do
      child = create(:person, date_of_birth: Date.new(1990, 1, 1))
      child.parentship.update!(father: parent)

      parent.date_of_birth = Date.new(2000, 1, 1)

      expect(parent).not_to be_valid
      expect(parent.errors[:date_of_birth]).not_to be_empty
    end

    it 'allows a parent to be born before the child' do
      child = create(:person, date_of_birth: Date.new(1990, 1, 1))
      child.parentship.update!(father: parent)

      parent.date_of_birth = Date.new(1970, 1, 1)

      expect(parent).to be_valid
    end
  end

  describe '#family_chart_node' do
    let!(:father) { create(:person, first_name: 'Father', last_name: 'Doe', gender: 'male') }
    let!(:mother) { create(:person, first_name: 'Mother', last_name: 'Doe', gender: 'female') }
    let!(:child) { create(:person, first_name: 'Child', last_name: 'Doe', gender: 'male') }

    before do
      child.parentship.update!(father: father, mother: mother)
    end

    it 'exports id, data and rels in family-chart format' do
      node = child.family_chart_node

      expect(node[:id]).to eq(child.id.to_s)
      expect(node[:person_id]).to eq(child.id)
      expect(node[:data]['gender']).to eq('M')
      expect(node[:rels][:parents]).to contain_exactly(father.id.to_s, mother.id.to_s)
    end
  end
end
