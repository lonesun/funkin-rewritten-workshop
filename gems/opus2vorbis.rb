#!/usr/bin/env ruby
# frozen_string_literal: true

# ------------------------------------------------------------------------------
# opus2vorbis.rb — Ensure audio files are LÖVE-compatible Ogg Vorbis via ffmpeg
# ------------------------------------------------------------------------------

require "open3"
require "fileutils"

module Opus2Vorbis
  def self.codec(path)
    out, status = Open3.capture2(
      "ffprobe", "-v", "error", "-select_streams", "a:0",
      "-show_entries", "stream=codec_name", "-of", "default=nw=1:nk=1", path
    )
    status.success? ? out.strip.downcase : nil
  end

  def self.ensure_vorbis(path, out_path: nil, quality: 5, force: false)
    raise "File not found: #{path}" unless File.exist?(path)

    cur = codec(path)
    target = out_path || path
    FileUtils.mkdir_p(File.dirname(target))

    if cur == "vorbis" && File.extname(target).downcase == ".ogg" && !force
      FileUtils.cp(path, target) if target != path
      return { status: :skipped, codec: cur, path: target }
    end

    tmp = "#{target}.tmp.ogg"
    _, err, st = Open3.capture3(
      "ffmpeg", "-y", "-v", "error", "-i", path,
      "-c:a", "libvorbis", "-q:a", quality.to_s, tmp
    )
    unless st.success?
      FileUtils.rm_f(tmp)
      raise "ffmpeg failed on #{path}: #{err.strip}"
    end

    FileUtils.mv(tmp, target)
    { status: :converted, from: cur || "unknown", path: target }
  end
end

if __FILE__ == $PROGRAM_NAME
  require "optparse"

  opts = { quality: 5, force: false }
  parser = OptionParser.new do |o|
    o.banner = "Usage: ruby opus2vorbis.rb [options] FILE [FILE ...]"
    o.on("-q", "--quality N", Integer, "Vorbis quality 0-10 (default: 5)") { |v| opts[:quality] = v }
    o.on("-o", "--out PATH", "Output path (single input file only)") { |v| opts[:out] = v }
    o.on("-f", "--force", "Re-encode even if already Vorbis") { opts[:force] = true }
  end
  parser.parse!
  abort parser.help if ARGV.empty?
  abort "--out can only be used with a single input file" if opts[:out] && ARGV.size > 1

  ARGV.each do |path|
    res = Opus2Vorbis.ensure_vorbis(path, out_path: opts[:out], quality: opts[:quality], force: opts[:force])
    puts "[#{res[:status]}] #{res[:path]} (#{res[:from] ? "#{res[:from]} -> vorbis" : res[:codec]})"
  end
end
