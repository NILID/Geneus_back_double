# frozen_string_literal: true

require 'mini_magick'
require 'tempfile'

# Готовит квадратную миниатюру аватара персоны (160×160).
#
# Оригинал остаётся в +avatar+, а +avatar_thumbnail+ хранится отдельным
# вложением в том же Active Storage сервисе.
class PersonAvatarImageDerivatives
  THUMBNAIL_SIZE = 160
  JPEG_QUALITY = 85

  EXTENSIONS = {
    'image/jpeg' => 'jpg',
    'image/png' => 'png',
    'image/webp' => 'webp',
    'image/gif' => 'gif'
  }.freeze

  CONTENT_TYPES = {
    'jpg' => 'image/jpeg',
    'png' => 'image/png',
    'webp' => 'image/webp',
    'gif' => 'image/gif'
  }.freeze

  def initialize(person, source_path: nil)
    @person = person
    @source_path = source_path.to_s.presence
  end

  # Генерирует миниатюру, только если её ещё нет.
  def generate_missing!
    return unless @person.avatar.attached?
    return if @person.avatar_thumbnail.attached?

    with_source { |source| generate_thumbnail(source) }
  end

  # Полностью пересобирает миниатюру, например после замены аватара.
  def regenerate!
    return unless @person.avatar.attached?

    purge_attachment(:avatar_thumbnail)
    generate_missing!
  end

  private

  def with_source
    if @source_path && File.exist?(@source_path)
      yield @source_path
    else
      @person.avatar.open { |file| yield file.path }
    end
  end

  def generate_thumbnail(source_path)
    format = EXTENSIONS.fetch(@person.avatar.content_type, 'jpg')
    content_type = CONTENT_TYPES.fetch(format, 'image/jpeg')

    image = MiniMagick::Image.open(source_path)
    image.auto_orient
    # Заполняем квадрат по меньшей стороне и обрезаем лишнее по центру.
    image.resize "#{THUMBNAIL_SIZE}x#{THUMBNAIL_SIZE}^"
    image.gravity 'center'
    image.extent "#{THUMBNAIL_SIZE}x#{THUMBNAIL_SIZE}"
    image.strip
    image.quality JPEG_QUALITY if %w[jpg webp].include?(format)
    image.format(format)

    Tempfile.create(['person-avatar-thumbnail', ".#{format}"]) do |output|
      output.binmode
      image.write(output.path)
      output.rewind

      @person.avatar_thumbnail.attach(
        io: output,
        filename: derivative_filename(format),
        content_type: content_type
      )
    end
  end

  def purge_attachment(name)
    attachment = @person.public_send(name)
    attachment.purge if attachment.attached?
  end

  def derivative_filename(format)
    "#{@person.avatar.filename.base}-avatar-thumbnail.#{format}"
  end
end
