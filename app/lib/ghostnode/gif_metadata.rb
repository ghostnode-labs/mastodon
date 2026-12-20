# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode: metadata removal for still GIF uploads (stage R4, review). Own code, written from the GIF89a specification
# (https://www.w3.org/Graphics/GIF/spec-gif89a.txt); the block walk follows the same structure as upstream's GifReader
# (lib/paperclip/gif_transcoder.rb, Mastodon v5.0.4, AGPL-3.0-or-later) - read for orientation only, no code taken.
#
# Why: Mastodon turns animated GIFs into videos (ffmpeg, -map_metadata -1), but a still GIF is stored byte for byte as uploaded,
# and libvips may not save GIF in Mastodon (config/initializers/vips.rb). A GIF can carry free text in comment extensions,
# application extensions (XMP, ICC, vendor data) and plain-text extensions. This rewrites the file and keeps only what the
# picture needs: header, screen descriptor, colour tables, graphic control extensions, image blocks, the NETSCAPE2.0 loop count.
# Everything after the trailer is dropped. Fail closed: anything that does not parse raises Error (the upload is refused).
module Ghostnode
  module GifMetadata
    class Error < StandardError; end

    HEADERS = %w(GIF87a GIF89a).freeze
    IMAGE = 0x2c
    EXTENSION = 0x21
    TRAILER = 0x3b
    GRAPHIC_CONTROL = 0xf9
    APPLICATION = 0xff
    LOOP_APPLICATION = 'NETSCAPE2.0'

    class << self
      # Writes a cleaned copy of the GIF at +source_path+ to a new temp file and returns it (opened, binary).
      def stripped_tempfile(source_path, basename = 'gif')
        out = Paperclip::TempfileFactory.new.generate("#{basename}.gif")
        out.binmode
        out.write(strip(File.binread(source_path)))
        out.flush
        out.rewind
        out
      end

      def strip(data)
        reader = Reader.new(data.b)
        out = +''.b

        header = reader.take(6)
        raise Error, 'not a GIF' unless HEADERS.include?(header)

        out << header
        screen = reader.take(7)
        out << screen
        out << reader.take(color_table_size(screen.getbyte(4))) if screen.getbyte(4).anybits?(0x80)

        images = 0
        loop do
          case reader.byte
          when IMAGE
            out << IMAGE.chr << image_block(reader)
            images += 1
          when EXTENSION
            out << extension_block(reader)
          when TRAILER
            out << TRAILER.chr
            break
          else
            raise Error, 'unknown GIF block'
          end
        end
        raise Error, 'GIF without image' if images.zero?

        out
      end

      private

      def color_table_size(packed)
        3 * (1 << ((packed & 0x07) + 1))
      end

      def image_block(reader)
        descriptor = reader.take(9)
        block = descriptor.dup
        block << reader.take(color_table_size(descriptor.getbyte(8))) if descriptor.getbyte(8).anybits?(0x80)
        min_code_size = reader.take(1)
        raise Error, 'bad LZW code size' unless (2..12).cover?(min_code_size.getbyte(0))

        block << min_code_size << sub_blocks(reader)
      end

      # Returns the bytes to keep for one extension (empty string = dropped).
      def extension_block(reader)
        label = reader.byte
        case label
        when GRAPHIC_CONTROL
          size = reader.byte
          raise Error, 'bad graphic control extension' unless size == 4

          fields = reader.take(4)
          raise Error, 'bad graphic control extension' unless reader.byte.zero?

          (+"\x21\xF9\x04".b) << fields << "\x00".b
        when APPLICATION
          data = sub_blocks(reader, keep: true)
          loop_extension(data)
        else # comment (0xfe), plain text (0x01) and unknown extensions carry no picture data
          sub_blocks(reader)
          ''.b
        end
      end

      # Keeps only a well-formed NETSCAPE2.0 loop count, rebuilt from its numbers.
      def loop_extension(blocks)
        return ''.b unless blocks.size >= 2 && blocks[0] == LOOP_APPLICATION && blocks[1].bytesize == 3 && blocks[1].getbyte(0) == 1

        (+"\x21\xFF\x0B".b) << LOOP_APPLICATION.b << "\x03\x01".b << blocks[1].byteslice(1, 2) << "\x00".b
      end

      # Reads data sub-blocks up to the terminator. keep: false returns the raw bytes (incl. terminator) for image data,
      # keep: true returns the list of block payloads.
      def sub_blocks(reader, keep: false)
        raw = +''.b
        payloads = []
        loop do
          size = reader.byte
          raw << size.chr
          break if size.zero?

          payload = reader.take(size)
          keep ? payloads << payload : raw << payload
        end
        keep ? payloads : raw
      end
    end

    class Reader
      def initialize(data)
        @data = data
        @pos = 0
      end

      def byte
        raise Error, 'truncated GIF' if @pos >= @data.bytesize

        value = @data.getbyte(@pos)
        @pos += 1
        value
      end

      def take(count)
        raise Error, 'truncated GIF' if @pos + count > @data.bytesize

        chunk = @data.byteslice(@pos, count)
        @pos += count
        chunk
      end
    end
  end
end
