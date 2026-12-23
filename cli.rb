#!/usr/bin/env ruby
# frozen_string_literal: true

# ------------------------------------------------------------------------------
# cli.rb — Unified Workshop CLI (MIDI -> Lua charts + Ogg Vorbis audio prep)
# ------------------------------------------------------------------------------

require "optparse"
require "fileutils"
require_relative "gems/mid2chart"
require_relative "gems/opus2vorbis"

module WorkshopCLI
  USAGE = <<~TEXT
    Usage: ruby workshop/cli.rb <command> [options]

    Commands:
      inspect   Inspect MIDI files (PPQN, tempo, pitches, first notes)
      chart     Convert Boyfriend + Opponent MIDI files to a .lua chart
      audio     Ensure audio files are LÖVE-compatible Ogg Vorbis
      build     Run chart generation + audio Vorbis prep in one step
  TEXT

  def self.parse_pitch_map(spec)
    return {} unless spec
    spec.split(",").each_with_object({}) do |pair, acc|
      p, l = pair.split(":").map(&:to_i)
      acc[p] = l
    end
  end

  def self.inspect_midi(paths)
    abort "Usage: cli.rb inspect FILE.mid [FILE.mid ...]" if paths.empty?
    paths.each do |path|
      info    = Midi.extract_notes(Midi.parse_file(path))
      notes   = info[:notes]
      pitches = notes.map(&:pitch)
      puts "=== #{File.basename(path)} ==="
      puts "  PPQN: #{info[:ppqn]} | Tempos: #{info[:tempos].inspect} | TimeSigs: #{info[:time_sigs].inspect}"
      puts "  Notes: #{notes.size} | Pitch range: #{pitches.min}..#{pitches.max} | Unique pitches: #{pitches.uniq.sort.inspect}"
      puts "  First 5 notes: #{notes.first(5).map { |n| [n.start_ms.round(1), (n.end_ms - n.start_ms).round(1), n.pitch] }.inspect}"
    end
  end

  def self.run_chart(argv)
    opts = { speed: 1.0, map: {} }
    parser = OptionParser.new do |o|
      o.banner = "Usage: cli.rb chart --bf ALTO.mid --opp TENOR.mid [options]"
      o.on("--bf PATH", "Boyfriend MIDI track") { |v| opts[:bf] = v }
      o.on("--opp PATH", "Opponent MIDI track") { |v| opts[:opp] = v }
      o.on("--speed N", Float, "Chart scroll speed (default: 1.0)") { |v| opts[:speed] = v }
      o.on("--sustain-ms N", Float, "Minimum note duration (ms) for hold notes") { |v| opts[:sustain_ms] = v }
      o.on("--map SPEC", "Explicit pitch:lane map, e.g. 55:0,60:1,62:2") { |v| opts[:map] = parse_pitch_map(v) }
      o.on("-o", "--out PATH", "Write Lua chart to file (default: stdout)") { |v| opts[:out] = v }
    end
    parser.parse!(argv)
    abort parser.help unless opts[:bf] && opts[:opp]

    bf_info  = Midi.extract_notes(Midi.parse_file(opts[:bf]))
    opp_info = Midi.extract_notes(Midi.parse_file(opts[:opp]))
    chart    = ChartMatrix.translate(
      bf_info: bf_info, opp_info: opp_info,
      speed: opts[:speed], sustain_ms: opts[:sustain_ms], pitch_overrides: opts[:map]
    )
    lua = ChartMatrix.to_lua(chart)

    if opts[:out]
      FileUtils.mkdir_p(File.dirname(opts[:out]))
      File.write(opts[:out], lua + "\n")
      puts "[chart] wrote #{opts[:out]} (#{chart[:sections].size} sections)"
    else
      puts lua
    end
  end

  def self.run_audio(argv)
    opts = { quality: 5, force: false }
    parser = OptionParser.new do |o|
      o.banner = "Usage: cli.rb audio [options] FILE [FILE ...]"
      o.on("-q", "--quality N", Integer, "Vorbis quality 0-10 (default: 5)") { |v| opts[:quality] = v }
      o.on("-o", "--out PATH", "Output path (single input file only)") { |v| opts[:out] = v }
      o.on("-f", "--force", "Re-encode even if already Vorbis") { opts[:force] = true }
    end
    parser.parse!(argv)
    abort parser.help if argv.empty?
    abort "--out can only be used with a single input file" if opts[:out] && argv.size > 1

    argv.each do |path|
      res = Opus2Vorbis.ensure_vorbis(path, out_path: opts[:out], quality: opts[:quality], force: opts[:force])
      puts "[audio:#{res[:status]}] #{res[:path]} (#{res[:from] ? "#{res[:from]} -> vorbis" : res[:codec]})"
    end
  end

  def self.run_build(argv)
    opts = { speed: 1.0, map: {}, audio: [], quality: 5, force: false }
    parser = OptionParser.new do |o|
      o.banner = "Usage: cli.rb build --bf ALTO.mid --opp TENOR.mid -o CHART.lua [--audio FILE ...]"
      o.on("--bf PATH", "Boyfriend MIDI track") { |v| opts[:bf] = v }
      o.on("--opp PATH", "Opponent MIDI track") { |v| opts[:opp] = v }
      o.on("-o", "--out PATH", "Output Lua chart path") { |v| opts[:out] = v }
      o.on("--speed N", Float, "Chart scroll speed (default: 1.0)") { |v| opts[:speed] = v }
      o.on("--sustain-ms N", Float, "Minimum note duration (ms) for hold notes") { |v| opts[:sustain_ms] = v }
      o.on("--map SPEC", "Explicit pitch:lane map, e.g. 55:0,60:1,62:2") { |v| opts[:map] = parse_pitch_map(v) }
      o.on("--audio PATHS", Array, "Comma-separated audio files to ensure as Ogg Vorbis") { |v| opts[:audio].concat(v) }
      o.on("-q", "--quality N", Integer, "Vorbis quality 0-10 (default: 5)") { |v| opts[:quality] = v }
      o.on("-f", "--force", "Force audio re-encode") { opts[:force] = true }
    end
    parser.parse!(argv)
    abort parser.help unless opts[:bf] && opts[:opp] && opts[:out]

    chart_args = ["--bf", opts[:bf], "--opp", opts[:opp], "--speed", opts[:speed].to_s, "-o", opts[:out]]
    chart_args += ["--sustain-ms", opts[:sustain_ms].to_s] if opts[:sustain_ms]
    chart_args += ["--map", opts[:map].map { |k, v| "#{k}:#{v}" }.join(",")] unless opts[:map].empty?
    run_chart(chart_args)

    opts[:audio].concat(argv).each do |path|
      res = Opus2Vorbis.ensure_vorbis(path, quality: opts[:quality], force: opts[:force])
      puts "[audio:#{res[:status]}] #{res[:path]} (#{res[:from] ? "#{res[:from]} -> vorbis" : res[:codec]})"
    end
  end

  def self.run(argv)
    cmd = argv.shift
    case cmd
    when "inspect" then inspect_midi(argv)
    when "chart"   then run_chart(argv)
    when "audio"   then run_audio(argv)
    when "build"   then run_build(argv)
    else                puts USAGE
    end
  end
end

WorkshopCLI.run(ARGV) if __FILE__ == $PROGRAM_NAME
