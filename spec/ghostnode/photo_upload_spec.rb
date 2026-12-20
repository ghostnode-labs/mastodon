# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

require 'rails_helper'

# GhostNode fork, stage R4: the upload path as an app or the web UI uses it (POST /api/v2/media): EXIF/GPS must be gone from
# everything that is stored, and a post may carry the configured number of images. Mastodon strips metadata in
# Paperclip::VipsLazyThumbnail (needs_metadata_stripping?) - this spec proves it for the real request path.
RSpec.describe 'GhostNode photo upload', :attachment_processing, type: :request do
  let(:user) { Fabricate(:user) }
  let(:headers) { { 'Authorization' => "Bearer #{Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: 'read write').token}" } }

  # JPEG with GPS position, camera data, time and a comment (written by libvips)
  def jpeg_with_gps(path)
    Vips::Image.black(96, 64, bands: 3).copy(interpretation: :srgb).cast(:uchar).mutate do |m|
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd0-Make', 'GhostCam')
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd0-Model', 'Secret-Model-9000')
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd0-ImageDescription', 'Secret-Home-Address')
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd2-DateTimeOriginal', '2026:12:20 12:00:00')
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd3-GPSLatitudeRef', 'N')
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd3-GPSLatitude', '52/1 31/1 0/1')
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd3-GPSLongitudeRef', 'E')
      m.set_type!(GObject::GSTR_TYPE, 'exif-ifd3-GPSLongitude', '13/1 24/1 0/1')
    end.write_to_file(path)
    path
  end

  it 'strips EXIF and GPS from original and preview of an image sent to /api/v2/media' do
    Dir.mktmpdir do |dir|
      source = jpeg_with_gps(File.join(dir, 'photo.jpg'))
      raw = File.binread(source)
      expect(raw).to include('Secret-Model-9000', 'Secret-Home-Address') # the fixture really carries personal data
      expect(Vips::Image.new_from_file(source).get_fields).to include('exif-ifd3-GPSLatitude')

      post '/api/v2/media', headers: headers, params: { file: Rack::Test::UploadedFile.new(source, 'image/jpeg'), description: 'Ein Bild' }
      expect(response).to have_http_status(200).or have_http_status(202)

      media = MediaAttachment.order(:id).last
      expect(media).to be_image
      %i(original small).each do |style|
        path = media.file.path(style)
        data = File.binread(path)
        expect(data).to_not match(/Secret-|GhostCam|2026:12:20/), "#{style} still carries personal values"
        fields = Vips::Image.new_from_file(path).get_fields
        expect(fields.grep(/gps|ifd3|Make|Model|ImageDescription|DateTimeOriginal|Artist|Software|MakerNote|UserComment|xmp|iptc/i)).to be_empty, "#{style} keeps #{fields.grep(/gps|ifd3/i)}"
      end
    end
  end

  it 'lets a post carry 10 uploaded images and refuses the 11th' do
    ids = Array.new(11) do
      post '/api/v2/media', headers: headers, params: { file: fixture_file_upload('attachment.jpg', 'image/jpeg') }
      response.parsed_body['id']
    end

    post '/api/v1/statuses', headers: headers, params: { status: 'zehn', media_ids: ids.first(10) }
    expect(response).to have_http_status(200)
    expect(response.parsed_body['media_attachments'].size).to eq 10

    post '/api/v1/statuses', headers: headers, params: { status: 'elf', media_ids: ids }
    expect(response).to have_http_status(422)
  end
end
