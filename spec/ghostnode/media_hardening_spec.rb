# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode fork, stage R2 (docs/PLAN.md section 5a.5/5a.6): upload limits and metadata handling of the unchanged
# upstream pipeline, plus the 10-images-per-post patch.
require 'rails_helper'

RSpec.describe 'Media hardening', :attachment_processing do # rubocop:disable RSpec/DescribeClass
  let(:account) { Fabricate(:account) }

  # JPEG with GPS position, camera model and a comment in EXIF (written by libvips)
  def jpeg_with_metadata(path)
    image = Vips::Image.black(64, 48, bands: 3).copy(interpretation: :srgb).cast(:uchar).mutate do |m|
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd0-Make', 'GhostCam')
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd0-Model', 'Secret-Model-9000')
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd0-Artist', 'Secret-Artist-9000')
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd0-Software', 'Secret-Software-9000')
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd0-DateTime', '2026:12:20 12:00:00')
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd3-GPSLatitudeRef', 'N')
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd3-GPSLongitudeRef', 'E')
    end
    image.write_to_file(path)
    path
  end

  describe 'metadata (EXIF/GPS) stripping of local uploads' do
    it 'removes EXIF, GPS and other metadata from the stored original and the preview' do
      Dir.mktmpdir do |dir|
        source = jpeg_with_metadata(File.join(dir, 'photo.jpg'))
        expect(File.binread(source)).to include('Secret-Model-9000') # fixture really carries metadata

        media = MediaAttachment.create!(account: account, file: File.open(source))

        %i(original small).each do |style|
          data = File.binread(media.file.path(style))
          expect(data).to_not match(/Secret-|GhostCam|2026:12:20/), "#{style} still carries personal EXIF values"
          fields = Vips::Image.new_from_file(media.file.path(style)).get_fields
          # libvips writes a neutral technical EXIF block (orientation, resolution, pixel size, colour space) on save;
          # camera, author, software, time and GPS data must be gone.
          expect(fields.grep(/gps|ifd3|Make|Model|Artist|Software|DateTime|Copyright|MakerNote|UserComment|xmp|iptc|icc/i)).to be_empty
        end
      end
    end
  end

  describe 'accepted file types' do
    it 'allows only JPEG, PNG, GIF and WebP images (no SVG, no HEIC/AVIF)' do
      expect(MediaAttachment::IMAGE_MIME_TYPES).to contain_exactly('image/jpeg', 'image/png', 'image/gif', 'image/webp')
      expect(MediaAttachment::IMAGE_FILE_EXTENSIONS).to contain_exactly('.jpg', '.jpeg', '.png', '.gif', '.webp')
      expect(MediaAttachment::IMAGE_CONVERTIBLE_MIME_TYPES).to be_empty
    end

    it 'rejects an SVG upload even when it is declared as PNG' do
      Dir.mktmpdir do |dir|
        path = File.join(dir, 'x.png')
        File.write(path, '<svg xmlns="http://www.w3.org/2000/svg" onload="alert(1)"><script>alert(1)</script></svg>')
        media = MediaAttachment.new(account: account, file: Rack::Test::UploadedFile.new(path, 'image/png'))
        expect(media).to_not be_valid
      end
    end

    it 'rejects an SVG upload declared as SVG' do
      Dir.mktmpdir do |dir|
        path = File.join(dir, 'x.svg')
        File.write(path, '<svg xmlns="http://www.w3.org/2000/svg"></svg>')
        media = MediaAttachment.new(account: account, file: Rack::Test::UploadedFile.new(path, 'image/svg+xml'))
        expect(media).to_not be_valid
      end
    end
  end

  describe 'pixel bombs' do
    it 'limits images to 7680x4320 (33.2 MP, below the 40 MP of section 5a.6) and GIFs to 1280x720' do
      expect(Attachmentable::MAX_MATRIX_LIMIT).to eq 7680 * 4320
      expect(Attachmentable::MAX_MATRIX_LIMIT).to be <= 40_000_000
      expect(Attachmentable::GIF_MATRIX_LIMIT).to eq 1280 * 720
    end

    it 'refuses an oversized image before it is decoded' do
      allow(FastImage).to receive(:size).and_return([9000, 9000])
      Dir.mktmpdir do |dir|
        source = jpeg_with_metadata(File.join(dir, 'big.jpg'))
        expect { MediaAttachment.create!(account: account, file: File.open(source)) }.to raise_error(Mastodon::DimensionsValidationError)
      end
    end

    it 'refuses an oversized GIF' do
      allow(FastImage).to receive(:size).and_return([2000, 2000])
      expect { MediaAttachment.new(account: account, file: File.open(file_fixture('attachment.gif'))) }
        .to raise_error(Mastodon::DimensionsValidationError)
    end

    it 'caps the stored original at 3840x2160 and the file size at 16 MB' do
      expect(MediaAttachment::IMAGE_STYLES[:original][:pixels]).to eq 3840 * 2160
      expect(MediaAttachment::IMAGE_LIMIT).to eq 16.megabytes
    end
  end

  describe 'images per post (GhostNode: 10 instead of 4)' do
    it 'is 10' do
      expect(Status::MEDIA_ATTACHMENTS_LIMIT).to eq 10
    end

    it 'is announced to apps in the instance APIs' do
      expect(REST::InstanceSerializer.new(InstancePresenter.new).as_json.dig(:configuration, :statuses, :max_media_attachments)).to eq 10
    end

    it 'lets a local user post 10 images and refuses 11' do
      user = Fabricate(:user)
      media = Fabricate.times(11, :media_attachment, account: user.account, status: nil)

      status = PostStatusService.new.call(user.account, text: 'ten', media_ids: media.first(10).map(&:id))
      expect(status.ordered_media_attachments.size).to eq 10

      expect { PostStatusService.new.call(user.account, text: 'eleven', media_ids: media.map(&:id)) }
        .to raise_error(Mastodon::ValidationError, /10/)
    end

    it 'keeps at most 10 attachments of a remote status' do
      status = Fabricate(:status)
      status.media_attachments << Fabricate.times(12, :media_attachment, account: status.account, status: nil)
      expect(status.ordered_media_attachments.size).to eq 10
    end
  end
end
