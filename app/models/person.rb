class Person < ApplicationRecord
  include Tokenable
  include Rails.application.routes.url_helpers

  audited

  after_create :create_parentship

  before_validation :normalize_year_only_date_flags

  has_one_attached :avatar, service: Geneus::ActiveStorageServices.avatar
  has_one_attached :avatar_thumbnail, service: Geneus::ActiveStorageServices.avatar

  validate :acceptable_avatar, if: -> { avatar.attached? }

  has_many :partnerships, :dependent => :destroy
  accepts_nested_attributes_for :partnerships, update_only: true
  has_many :partners, through: :partnerships, :source => :partner
 
  has_one :parentship, dependent: :destroy
  has_one :mother, through: :parentship, source: :mother
  has_one :father, through: :parentship, source: :father

  # Rows where this person is another person's parent (FK on parentships.father_id / mother_id).
  has_many :parentships_as_father,
           class_name: 'Parentship',
           foreign_key: :father_id,
           inverse_of: :father,
           dependent: :nullify
  has_many :parentships_as_mother,
           class_name: 'Parentship',
           foreign_key: :mother_id,
           inverse_of: :mother,
           dependent: :nullify

  has_many :gallery_photo_person_tags, dependent: :destroy
  has_many :tagged_gallery_photos,
           -> { reorder(created_at: :desc) },
           through: :gallery_photo_person_tags,
           source: :gallery_photo

  has_many :person_facts, dependent: :destroy

  has_many :users, dependent: :nullify

  accepts_nested_attributes_for :parentship

  scope :men,   -> { where(gender: 'male') }
  scope :women, -> { where(gender: 'female') }

  # Resolves numeric id first, then +chart_id+ (for /api/v1/people/:id from the SPA).
  def self.find_for_api!(param)
    key = param.to_s
    if key.match?(/\A\d+\z/)
      find(key)
    else
      find_by!(chart_id: key)
    end
  end

  # Tokenable: search / token-create use +first_name+ instead of removed +name+.
  def self.get_attr
    :first_name
  end

  # named_scope :parents, { :include => [ :mother, :father ] }

  validate :first_or_last_name_present
  validates :chart_id, uniqueness: { allow_blank: true }
  validates_inclusion_of :gender,
    in: %w( male female ),
    message: 'must be specified'
  validates_date :date_of_birth, {
    :on_or_before => :today,
    :on_or_before_message => 'must be before today',
    :allow_blank => true
  }
  validates_date :date_of_death, {
    :on_or_before => :today,
    :on_or_before_message => 'must be before today',
    :allow_blank => true
  }
  validate :death_date_not_before_birth
  validate :birth_date_not_before_parents, if: :check_relative_birth_dates?
  validate :birth_date_not_after_children, if: :check_relative_birth_dates?

  validates :birth_latitude,
            numericality: { greater_than_or_equal_to: -90, less_than_or_equal_to: 90, allow_nil: true }
  validates :birth_longitude,
            numericality: { greater_than_or_equal_to: -180, less_than_or_equal_to: 180, allow_nil: true }
  validates :death_latitude,
            numericality: { greater_than_or_equal_to: -90, less_than_or_equal_to: 90, allow_nil: true }
  validates :death_longitude,
            numericality: { greater_than_or_equal_to: -180, less_than_or_equal_to: 180, allow_nil: true }

  validate :birth_coordinates_pair
  validate :death_coordinates_pair

  def birth_coordinates_pair
    return if birth_latitude.blank? && birth_longitude.blank?
    return if birth_latitude.present? && birth_longitude.present?

    errors.add(:base, 'Широта и долгота места рождения должны быть заданы вместе или обе пусты')
  end

  def death_coordinates_pair
    return if death_latitude.blank? && death_longitude.blank?
    return if death_latitude.present? && death_longitude.present?

    errors.add(:base, 'Широта и долгота места смерти должны быть заданы вместе или обе пусты')
  end

  def first_or_last_name_present
    return if first_name.present? || last_name.present?

    errors.add(:base, 'Укажите имя или фамилию')
  end

  # Если хотя бы одна из дат задана «только годом», сравниваем годы, иначе — полные даты.
  def death_date_not_before_birth
    return if date_of_birth.blank? || date_of_death.blank?

    before_birth =
      if birth_date_year_only? || death_date_year_only?
        date_of_death.year < date_of_birth.year
      else
        date_of_death < date_of_birth
      end
    return unless before_birth

    errors.add(:date_of_death, 'must be after date of birth')
    errors.add(:date_of_birth, 'must be before date of death')
  end

  # Ребёнок не может родиться раньше своего родителя.
  # Если дата хотя бы у одного из них задана «только годом», сравниваем годы.
  def birth_date_not_before_parents
    parent = parent_born_after_child
    return unless parent

    errors.add(:date_of_birth, "не может быть раньше даты рождения родителя #{parent.full_name}")
  end

  def parent_born_after_child
    return nil if date_of_birth.blank?

    parent_ids = parentship_ids_for_validation
    return nil if parent_ids.empty?

    Person.where(id: parent_ids.compact.uniq).find do |parent|
      next false if parent.date_of_birth.blank?

      born_before?(parent)
    end
  end

  # Родитель не может родиться позже своего ребёнка.
  # Если дата хотя бы у одного из них задана «только годом», сравниваем годы.
  def birth_date_not_after_children
    child = child_born_before_parent
    return unless child

    errors.add(:date_of_birth, "не может быть позже даты рождения ребёнка #{child.full_name}")
  end

  def child_born_before_parent
    return nil if date_of_birth.blank?

    child_ids = children_ids_for_validation
    return nil if child_ids.empty?

    Person.where(id: child_ids).find do |child|
      next false if child.date_of_birth.blank?

      child.born_before?(self)
    end
  end

  def born_before?(other)
    if birth_date_year_only? || other.birth_date_year_only?
      date_of_birth.year < other.date_of_birth.year
    else
      date_of_birth < other.date_of_birth
    end
  end

  def children
    Person
      .joins(:parentship)
      .where(parentships: { father_id: id })
      .or(Person.joins(:parentship).where(parentships: { mother_id: id }))
      .distinct
      .order(:date_of_birth)
  end

  def children_ids
    children.pluck(:id)
  end

  def children_with(partner)
    return [] unless partner

    Person
      .joins(:parentship)
      .where(parentships: { father_id: id, mother_id: partner.id })
      .or(Person.joins(:parentship).where(parentships: { father_id: partner.id, mother_id: id }))
      .distinct
  end

  def add_child( child )
    raise ArgumentError, "Child must be a Person" unless child.is_a?(Person)

    if gender == 'male'
      parentships_as_father.find_or_create_by(person: child)
    elsif gender == 'female'
      parentships_as_mother.find_or_create_by(person: child)
    else
      errors.add(:base, "Cannot determine person's gender.")
      false
    end
  end

  def remove_child( child )
    raise ArgumentError, "Child must be a Person" unless child.is_a?(Person)

    association = gender == 'male' ? parentships_as_father : gender == 'female' ? parentships_as_mother : nil

    if association
      link = association.find_by(person: child)
      link&.destroy
    else
      errors.add(:base, "Cannot determine person's gender.")
      false
    end
  end

  def all_partners
    # TODO: добавить defacto-партнёров по необходимости (через детей)
    partners.order('partnerships.date_started')
  end

  def parents
    [mother, father].compact
  end

  def chart_external_id
    chart_id.presence || id.to_s
  end

  def family_chart_node(relationship_index: nil, request: nil)
    {
      id: chart_external_id,
      person_id: id,
      data: family_chart_data(request: request),
      rels: family_chart_relationships(relationship_index: relationship_index)
    }
  end

  def family_chart_relationships(relationship_index: nil)
    return relationship_index.rels_for(self) if relationship_index

    relationships = {}

    parent_ids = parents.map(&:chart_external_id)
    spouse_ids = partners.distinct.map(&:chart_external_id)
    child_ids = children.distinct.map(&:chart_external_id)

    relationships[:parents] = parent_ids unless parent_ids.empty?
    relationships[:spouses] = spouse_ids unless spouse_ids.empty?
    relationships[:children] = child_ids unless child_ids.empty?

    relationships
  end

  # === Данные для графа семьи — вынести в отдельный класс в будущем ===
  def family_chart_data(request: nil)
    {
      'first name' => first_name,
      'last name' => last_name,
      'avatar' => family_chart_avatar_url(request: request),
      'gender' => family_chart_gender,
      'birthday' => date_of_birth&.iso8601,
      'death' => date_of_death&.iso8601,
      'death_date_unknown' => death_date_unknown
    }.compact
  end

  def family_chart_gender
    gender == 'female' ? 'F' : 'M'
  end

  def full_name
    [first_name, last_name].compact_blank.join(' ')
  end

  # Для сеток, карточек и писем используем уменьшенную копию. Полноразмерный
  # +avatar+ нужен только для просмотра фото.
  def avatar_for_display
    avatar_thumbnail.attached? ? avatar_thumbnail : avatar
  end

  # === Генерация JSON для дерева — ВАЖНО: вынести в отдельный сервис! ===
  def ancestry_json
    person_data = attributes.except('created_at', 'updated_at').merge(
      'children' => [],
      'data' => { '$orn' => 'center' }
    )

    # Дети
    (parentships_as_father.to_a + parentships_as_mother.to_a).uniq.each do |child_ps|
      child = child_ps.person
      person_data['children'] << child.attributes.except('created_at', 'updated_at').merge(
        'data' => { '$orn' => 'top' },
        'children' => []
      )
    end

    # Партнёры
    partnerships.includes(partner: [:parentship]).each do |ps|
      partner = ps.partner
      next unless partner

      person_data['children'] << partner.attributes.except('created_at', 'updated_at').merge(
        'data' => { '$orn' => 'left' },
        'children' => []
      )
    end

    # Родители и предки
    parents.each do |parent|
      parent_data = parent.attributes.except('created_at', 'updated_at').merge(
        'data' => { '$orn' => 'bottom' },
        'children' => []
      )

      # Бабушки/дедушки
      parent.parents.each do |grandparent|
        grandparent_data = grandparent.attributes.except('created_at', 'updated_at').merge(
          'data' => { '$orn' => 'bottom' },
          'children' => []
        )

        # Прабабушки/прадедушки
        grandparent.parents.each do |great_grandparent|
          ggp_data = great_grandparent.attributes.except('created_at', 'updated_at').merge(
            'data' => { '$orn' => 'bottom' }
          )
          grandparent_data['children'] << ggp_data
        end

        parent_data['children'] << grandparent_data
      end

      person_data['children'] << parent_data
    end

    person_data.to_json
  end

  private

  # Проверяем при создании персоны и при изменении её даты рождения, чтобы
  # не блокировать несвязанные правки уже существующих противоречивых данных.
  def check_relative_birth_dates?
    new_record? || will_save_change_to_date_of_birth?
  end

  # Не будим и не кешируем ассоциацию parents: при создании персоны
  # parentship ещё может быть не создан (after_create), а для существующей
  # персоны важнее актуальные значения из БД/загруженного объекта.
  def parentship_ids_for_validation
    parentship = association(:parentship).target
    if parentship
      [parentship.father_id, parentship.mother_id]
    elsif id
      Parentship.where(person_id: id).pluck(:father_id, :mother_id).flatten
    else
      []
    end
  end

  def children_ids_for_validation
    return [] unless id

    Parentship.where(father_id: id).or(Parentship.where(mother_id: id)).pluck(:person_id)
  end

  # Как в Api::V1::PersonSerializer — абсолютный URL от текущего запроса (не глобальный default_url_options).
  def family_chart_avatar_url(request:)
    Geneus::BlobPublicPath.url(avatar_for_display, request: request)
  end

  def acceptable_avatar
    allowed = GalleryPhoto::ALLOWED_TYPES
    unless allowed.include?(avatar.content_type)
      errors.add(:avatar, 'должен быть JPEG, PNG, WebP или GIF')
      return
    end

    max_size = GalleryPhoto::MAX_SIZE
    errors.add(:avatar, "слишком большой (максимум #{max_size / 1.megabyte} МБ)") if avatar.byte_size > max_size
  end

  def normalize_year_only_date_flags
    self.birth_date_year_only = false if date_of_birth.blank?
    self.death_date_year_only = false if date_of_death.blank?

    if death_date_unknown?
      self.date_of_death = nil
      self.death_date_year_only = false
    end
  end

  def create_parentship
    Parentship.find_or_create_by(person: self) if gender.present?
  end
end
