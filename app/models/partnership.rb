class Partnership < ApplicationRecord
  audited

  belongs_to :person
  belongs_to :partner, class_name: 'Person'

  after_create  :create_inverse, unless: :inverse_exists?
  after_update  :sync_inverse_date_started, if: :saved_change_to_date_started?
  after_destroy :destroy_inverses,   if: :inverse_exists?

  validates_presence_of :person,
                        :partner
  validates_uniqueness_of :partner_id, scope: :person_id, message: 'already exists.'
  validate :cannot_add_self
  validate :marriage_date_not_after_today
  validate :marriage_date_not_before_partners_birth

  def cannot_add_self
    errors.add(:base, 'Cannot add a person as their own partner.') if person == partner
  end

  def marriage_date_not_after_today
    return if date_started.blank? || date_started <= Date.current

    errors.add(:date_started, 'не может быть позже текущей даты')
  end

  def marriage_date_not_before_partners_birth
    return if date_started.blank?

    [person, partner].compact.each do |p|
      next if p.date_of_birth.blank? || date_started >= p.date_of_birth

      errors.add(:date_started, "не может быть раньше даты рождения (#{p.full_name})")
    end
  end

  def partner_of_person(someone)
    return partner if someone == person
    return person  if someone == partner
    return false
  end

  def create_inverse
    self.class.create(inverse_partnership.merge(date_started: date_started))
  end

  def sync_inverse_date_started
    inverses.update_all(date_started: date_started)
  end

  def destroy_inverses
    inverses.destroy_all
  end

  def inverse_exists?
    self.class.exists?(inverse_partnership)
  end

  def inverses
    self.class.where(inverse_partnership)
  end

  def inverse_partnership
    { partner_id: person_id, person_id: partner_id }
  end
end
