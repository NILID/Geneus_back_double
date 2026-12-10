# frozen_string_literal: true

require 'mini_magick'
require 'tempfile'

# Готовит уменьшенные копии фото галереи для сетки и полноэкранного просмотра.
#
# Оригинал остаётся в +image+, а +thumbnail+ (300 px) и +preview+ (1600 px)
# хранятся отдельными вложениями в том же Active Storage сервисе.
class GalleryPhotoImageDerivatives
  THUMBNAIL_SIZE = 300
  PREVIEW_SIZE = 1600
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

  def initialize(gallery_photo, source_path: nil)
    @gallery_photo = gallery_photo
    @source_path = source_path.to_s.presence
  end

  # Генерирует только отсутствующие производные. Удобно для rake-задачи
  # и повторных запусков.
  def generate_missing!
    return unless @gallery_photo.image.attached?

    derivatives = []
    derivatives << [:thumbnail, THUMBNAIL_SIZE] unless @gallery_photo.thumbnail.attached?
    derivatives << [:preview, PREVIEW_SIZE] unless @gallery_photo.preview.attached?
    return if derivatives.empty?

    with_source do |source|
      derivatives.each { |name, size| generate_derivative(name, size, source) }
    end
  end

  # Полностью пересобирает производные, например после замены оригинала.
  def regenerate!
    return unless @gallery_photo.image.attached?

    purge_attachment(:thumbnail)
    purge_attachment(:preview)
    generate_missing!
  end

  private

  def with_source
    if @source_path && File.exist?(@source_path)
      yield @source_path
    else
      @gallery_photo.image.open { |file| yield file.path }
    end
  end

  def generate_derivative(name, max_side, source_path)
    format = EXTENSIONS.fetch(@gallery_photo.image.content_type, 'jpg')
    content_type = CONTENT_TYPES.fetch(format, 'image/jpeg')

    image = MiniMagick::Image.open(source_path)
    image.auto_orient
    image.resize "#{max_side}x#{max_side}>"
    image.strip
    image.quality JPEG_QUALITY if %w[jpg webp].include?(format)
    image.format(format)

    Tempfile.create(["gallery-photo-#{name}", ".#{format}"]) do |output|
      output.binmode
      image.write(output.path)
      output.rewind

      @gallery_photo.public_send(name).attach(
        io: output,
        filename: derivative_filename(name, format),
        content_type: content_type
      )
    end
  end

  def purge_attachment(name)
    attachment = @gallery_photo.public_send(name)
    attachment.purge if attachment.attached?
  end

  def derivative_filename(name, format)
    "#{@gallery_photo.image.filename.base}-#{name}.#{format}"
  end
end
