# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode fork, stage R4 (review): no personal metadata may survive an upload in any allowed image format, neither in the
# original nor in the preview. JPEG is covered by photo_upload_spec.rb; this spec covers PNG (tEXt, zTXt, iTXt/XMP, eXIf),
# WebP (EXIF, XMP), static GIF (comment and application extensions) and animated GIF (converted to a video).
# HEIC/HEIF/AVIF are not accepted (MediaAttachment::IMAGE_MIME_TYPES) - checked here as well, so a later upstream change is noticed.
RSpec.describe 'GhostNode photo upload metadata', :attachment_processing, type: :request do
  let(:user) { Fabricate(:user) }
  let(:headers) { { 'Authorization' => "Bearer #{Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: 'read write').token}" } }
  let(:secret) { /Secret-|GhostCam/ }

  # libvips writes a fresh, minimal EXIF block of its own (orientation, resolution, size, colour space) when it saves PNG/WebP/JPEG.
  # Those tags describe the picture only; every other EXIF tag (camera, GPS, time, text, maker note ...) must be gone.
  let(:neutral_exif_fields) do
    %w(exif-data exif-ifd0-Orientation exif-ifd0-XResolution exif-ifd0-YResolution exif-ifd0-ResolutionUnit exif-ifd0-YCbCrPositioning
       exif-ifd2-ExifVersion exif-ifd2-ComponentsConfiguration exif-ifd2-FlashpixVersion exif-ifd2-ColorSpace
       exif-ifd2-PixelXDimension exif-ifd2-PixelYDimension)
  end

  def exif_blob
    jpeg = Vips::Image.black(8, 8, bands: 3).copy(interpretation: :srgb).cast(:uchar).mutate do |m|
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd0-Make', 'GhostCam')
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd0-ImageDescription', 'Secret-EXIF-Description')
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd3-GPSLatitudeRef', 'N')
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd3-GPSLatitude', '52/1 31/1 0/1')
    end.write_to_buffer('.jpg')
    Vips::Image.new_from_buffer(jpeg, '').get('exif-data')
  end

  def xmp(label)
    %(<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><rdf:Description>#{label}</rdf:Description></rdf:RDF></x:xmpmeta>)
  end

  def base_image(width = 96, height = 64)
    (Vips::Image.black(width, height, bands: 3) + [30, 60, 90]).cast(:uchar).copy(interpretation: :srgb)
  end

  # --- PNG -------------------------------------------------------------------------------------------------------------
  def png_chunk(type, data)
    [data.bytesize].pack('N') + type.b + data + [Zlib.crc32(type.b + data)].pack('N')
  end

  def png_chunk_types(data)
    types = []
    pos = 8
    while pos + 8 <= data.bytesize
      length = data.byteslice(pos, 4).unpack1('N')
      types << data.byteslice(pos + 4, 4)
      pos += 12 + length
    end
    types
  end

  def png_with_metadata(path)
    png = base_image.write_to_buffer('.png').b
    tiff = exif_blob.b
    tiff = tiff.byteslice(6..) if tiff.start_with?("Exif\0\0".b)
    extra = png_chunk('tEXt', "Comment\0Secret-PNG-tEXt".b) +
      png_chunk('zTXt', "Author\0\0".b + Zlib::Deflate.deflate('Secret-PNG-zTXt').b) +
      png_chunk('iTXt', "XML:com.adobe.xmp\0\0\0\0\0".b + xmp('Secret-PNG-XMP').b) +
      png_chunk('eXIf', tiff)
    File.binwrite(path, png.byteslice(0, png.bytesize - 12) + extra + png.byteslice(-12, 12))
    path
  end

  # --- WebP ------------------------------------------------------------------------------------------------------------
  def webp_with_metadata(path)
    blob = exif_blob
    base_image.mutate do |m|
      m.set_type!(Vips::BLOB_TYPE, 'exif-data', blob)
      m.set_type!(Vips::BLOB_TYPE, 'xmp-data', xmp('Secret-WEBP-XMP'))
    end.write_to_file(path)
    path
  end

  def riff_chunk_types(data)
    types = []
    pos = 12
    while pos + 8 <= data.bytesize
      length = data.byteslice(pos + 4, 4).unpack1('V')
      types << data.byteslice(pos, 4)
      pos += 8 + length + (length.odd? ? 1 : 0)
    end
    types
  end

  # --- GIF -------------------------------------------------------------------------------------------------------------
  def gif_sub_blocks(text)
    text.b.scan(/.{1,255}/mn).map { |part| part.bytesize.chr.b + part }.join + "\0".b
  end

  # comment extension + an XMP application extension right after the header and the global colour table
  def gif_with_metadata(gif)
    gif = gif.b
    flags = gif.getbyte(10)
    header = 13 + (flags.nobits?(0x80) ? 0 : 3 * (2**((flags & 0x07) + 1)))
    extra = "\x21\xFE".b + gif_sub_blocks('Secret-GIF-Comment') +
      "\x21\xFF\x0BXMP DataXMP".b + gif_sub_blocks(xmp('Secret-GIF-XMP'))
    gif.byteslice(0, header) + extra + gif.byteslice(header..)
  end

  # libvips may not save GIF inside Mastodon (config/initializers/vips.rb), so ffmpeg (needed by Mastodon anyway) builds the GIFs
  def gif_bytes(frames)
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'plain.gif')
      ok = system(Rails.configuration.x.ffmpeg_binary, '-nostdin', '-loglevel', 'error', '-f', 'lavfi', '-i', 'testsrc=size=64x48:rate=5',
                  '-frames:v', frames.to_s, '-y', path)
      raise 'ffmpeg could not build the GIF fixture' unless ok

      File.binread(path)
    end
  end

  def static_gif(path)
    File.binwrite(path, gif_with_metadata(gif_bytes(1)) + 'Secret-after-trailer'.b)
    path
  end

  def animated_gif(path)
    File.binwrite(path, gif_with_metadata(gif_bytes(3)))
    path
  end

  def upload(path, mime)
    expect(File.binread(path)).to match(secret) # the fixture really carries personal data
    post '/api/v2/media', headers: headers, params: { file: Rack::Test::UploadedFile.new(path, mime), description: 'Bild' }
    expect(response).to have_http_status(200).or have_http_status(202)
    MediaAttachment.order(:id).last
  end

  def stored_files(media)
    %i(original small).map { |style| media.file.path(style) }.select { |path| path && File.exist?(path) }
  end

  def expect_clean(media)
    files = stored_files(media)
    expect(files.size).to eq 2
    files.each do |path|
      data = File.binread(path)
      expect(data).to_not match(secret), "#{path} still carries personal values"
      next unless data.start_with?("\x89PNG".b, 'RIFF'.b, 'GIF8'.b, "\xFF\xD8".b)

      fields = Vips::Image.new_from_file(path).get_fields
      expect(fields.grep(/exif|xmp|iptc|comment|gps/i) - neutral_exif_fields).to be_empty, "#{path} keeps #{fields.inspect}"
    end
  end

  it 'strips tEXt, zTXt, iTXt (XMP) and eXIf from PNG uploads' do
    Dir.mktmpdir do |dir|
      source = png_with_metadata(File.join(dir, 'photo.png'))
      expect(png_chunk_types(File.binread(source))).to include('tEXt', 'zTXt', 'iTXt', 'eXIf')

      media = upload(source, 'image/png')
      expect(media).to be_image
      expect_clean(media)
      stored_files(media).map { |path| File.binread(path) }.select { |data| data.start_with?("\x89PNG".b) }.each do |data|
        expect(png_chunk_types(data) & %w(tEXt zTXt iTXt)).to be_empty # eXIf may only hold the neutral block (fields checked above)
      end
    end
  end

  it 'strips EXIF and XMP from WebP uploads' do
    Dir.mktmpdir do |dir|
      source = webp_with_metadata(File.join(dir, 'photo.webp'))
      expect(riff_chunk_types(File.binread(source))).to include('EXIF', 'XMP ')

      media = upload(source, 'image/webp')
      expect(media).to be_image
      expect_clean(media)
      stored_files(media).map { |path| File.binread(path) }.select { |data| data.start_with?('RIFF'.b) }.each do |data|
        expect(riff_chunk_types(data)).to_not include('XMP ') # EXIF may only hold the neutral block (fields checked above)
      end
    end
  end

  it 'strips comment and application extensions from a static GIF' do
    Dir.mktmpdir do |dir|
      media = upload(static_gif(File.join(dir, 'photo.gif')), 'image/gif')
      expect(media).to be_image
      expect_clean(media)
    end
  end

  it 'converts an animated GIF to a video without its metadata' do
    Dir.mktmpdir do |dir|
      media = upload(animated_gif(File.join(dir, 'anim.gif')), 'image/gif')
      expect(media).to be_gifv
      expect_clean(media)
    end
  end

  describe Ghostnode::GifMetadata do
    it 'keeps the picture, the frame timing and the loop count and drops everything else' do
      plain = gif_bytes(3)
      dirty = gif_with_metadata(plain) + 'Secret-after-trailer'.b
      clean = described_class.strip(dirty)

      expect(clean).to_not match(/Secret-|XMP DataXMP/)
      expect(clean).to end_with("\x3B".b)
      expect(clean).to include("\x21\xF9\x04".b)
      Dir.mktmpdir do |dir|
        File.binwrite(File.join(dir, 'a.gif'), plain)
        File.binwrite(File.join(dir, 'b.gif'), clean)
        before = Vips::Image.new_from_file(File.join(dir, 'a.gif'), n: -1)
        after = Vips::Image.new_from_file(File.join(dir, 'b.gif'), n: -1)
        expect(after.height).to eq before.height
        expect((after - before).abs.max).to eq 0
        expect(after.get('loop')).to eq before.get('loop') if before.get_fields.include?('loop')
      end
    end

    it 'refuses broken files instead of passing them through' do
      plain = gif_bytes(1)
      expect { described_class.strip(plain.byteslice(0, plain.bytesize - 20)) }.to raise_error(described_class::Error)
      expect { described_class.strip('GIF89a'.b) }.to raise_error(described_class::Error)
      expect { described_class.strip("\x89PNG\r\n\x1A\n".b + ('x' * 20)) }.to raise_error(described_class::Error)
      expect { described_class.strip(plain.byteslice(0, 13 + (3 * 256)) + "\x3B".b) }.to raise_error(described_class::Error, /without image/)
    end
  end

  it 'does not accept HEIC, HEIF or AVIF uploads' do
    expect(MediaAttachment::IMAGE_MIME_TYPES).to_not include('image/heic', 'image/heif', 'image/avif')
    expect(MediaAttachment::IMAGE_CONVERTIBLE_MIME_TYPES).to be_empty
  end
end
