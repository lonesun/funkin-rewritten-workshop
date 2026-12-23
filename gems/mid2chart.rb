#!/usr/bin/env ruby
# frozen_string_literal: true

# ------------------------------------------------------------------------------
# mid2chart.rb — Zero-gem MIDI -> Friday Night Funkin' Rewritten (.lua) chart
# ------------------------------------------------------------------------------

module Midi
  Event = Struct.new(:tick, :type, :data, keyword_init: true)
  Note  = Struct.new(:start_tick, :end_tick, :start_ms, :end_ms, :pitch, :velocity, :channel, keyword_init: true)

  def self.read_vlq(bytes, pos)
    val = 0
    loop do
      b = bytes.getbyte(pos); pos += 1
      val = (val << 7) | (b & 0x7F)
      return [val, pos] if (b & 0x80).zero?
    end
  end

  def self.parse_file(path)
    raw = File.binread(path)
    pos = 0

    hdr_id, hdr_len, format, ntrks, division = raw.byteslice(pos, 14).unpack("a4Nnnn")
    raise "Not a MIDI file: #{path}" unless hdr_id == "MThd" && hdr_len == 6
    raise "SMPTE time division not supported" if (division & 0x8000) != 0
    pos += 14

    tracks = Array.new(ntrks) do
      trk_id, trk_len = raw.byteslice(pos, 8).unpack("a4N")
      raise "Expected MTrk in #{path}, got #{trk_id.inspect}" unless trk_id == "MTrk"
      pos += 8
      trk_end = pos + trk_len
      tick = 0
      running_status = nil
      events = []

      while pos < trk_end
        delta, pos = read_vlq(raw, pos)
        tick += delta
        status = raw.getbyte(pos)

        if status < 0x80
          status = running_status or raise("Missing running status at #{pos}")
        else
          pos += 1
          running_status = status if status < 0xF0
        end

        case status
        when 0xFF # Meta event
          meta_type = raw.getbyte(pos); pos += 1
          len, pos  = read_vlq(raw, pos)
          payload   = raw.byteslice(pos, len); pos += len
          if meta_type == 0x51 && len == 3 # Set Tempo (us per quarter note)
            b0, b1, b2 = payload.unpack("CCC")
            events << Event.new(tick: tick, type: :tempo, data: (b0 << 16) | (b1 << 8) | b2)
          elsif meta_type == 0x58 && len >= 2 # Time Signature
            num, den_pow = payload.unpack("CC")
            events << Event.new(tick: tick, type: :time_sig, data: [num, 1 << den_pow])
          end
        when 0xF0, 0xF7 # SysEx
          len, pos = read_vlq(raw, pos); pos += len
        else
          kind = status & 0xF0
          chan = status & 0x0F
          d1 = raw.getbyte(pos); pos += 1
          d2 = (kind == 0xC0 || kind == 0xD0) ? nil : (v = raw.getbyte(pos); pos += 1; v)

          if kind == 0x90 && d2 > 0
            events << Event.new(tick: tick, type: :note_on, data: [chan, d1, d2])
          elsif kind == 0x80 || (kind == 0x90 && d2 == 0)
            events << Event.new(tick: tick, type: :note_off, data: [chan, d1])
          end
        end
      end

      events
    end

    { format: format, ppqn: division, tracks: tracks }
  end

  def self.extract_notes(midi)
    ppqn = midi[:ppqn].to_f
    all_events = midi[:tracks].flatten.sort_by.with_index { |e, i| [e.tick, e.type == :tempo ? 0 : 1, i] }

    # Build tempo map: [tick, ms_at_tick, us_per_quarter]
    tempo_map = [[0, 0.0, 500_000]] # default 120 BPM
    all_events.select { |e| e.type == :tempo }.each do |e|
      prev_tick, prev_ms, prev_us = tempo_map.last
      ms = prev_ms + ((e.tick - prev_tick) / ppqn) * (prev_us / 1000.0)
      tempo_map << [e.tick, ms, e.data]
    end

    tick_to_ms = lambda do |t|
      seg = tempo_map.rindex { |row| row[0] <= t } || 0
      base_tick, base_ms, us = tempo_map[seg]
      base_ms + ((t - base_tick) / ppqn) * (us / 1000.0)
    end

    active = Hash.new { |h, k| h[k] = [] }
    notes  = []

    all_events.each do |e|
      case e.type
      when :note_on
        chan, pitch, vel = e.data
        active[[chan, pitch]] << [e.tick, vel]
      when :note_off
        chan, pitch = e.data
        if (on = active[[chan, pitch]].shift)
          st_tick, vel = on
          notes << Note.new(
            start_tick: st_tick, end_tick: e.tick,
            start_ms: tick_to_ms.call(st_tick), end_ms: tick_to_ms.call(e.tick),
            pitch: pitch, velocity: vel, channel: chan
          )
        end
      end
    end

    time_sigs = all_events.select { |e| e.type == :time_sig }.map { |e| [e.tick, e.data] }
    tempos    = tempo_map.map { |t, ms, us| [t, ms, (60_000_000.0 / us).round(3)] }

    { notes: notes.sort_by(&:start_tick), tempos: tempos, time_sigs: time_sigs, ppqn: midi[:ppqn] }
  end
end

module ChartMatrix
  # Maps MIDI pitches to FNF 4-lane indices: 0=Left, 1=Down, 2=Up, 3=Right.
  def self.build_pitch_map(notes, overrides = {})
    return overrides unless overrides.empty?

    uniq = notes.map(&:pitch).uniq.sort
    return {} if uniq.empty?

    if uniq.size <= 4
      uniq.each_with_index.to_h { |p, idx| [p, idx] }
    else
      min_p, max_p = uniq.first, uniq.last
      span = [max_p - min_p, 1].max.to_f
      uniq.to_h { |p| [p, [((p - min_p) / span * 4).floor, 3].min] }
    end
  end

  def self.translate(bf_info:, opp_info:, speed: 1.0, sustain_ms: nil, pitch_overrides: {})
    ppqn = (bf_info[:ppqn] || opp_info[:ppqn] || 480).to_f
    bpm  = (opp_info[:tempos].last&.at(2) || bf_info[:tempos].last&.at(2) || 120.0).to_f
    num, den = (opp_info[:time_sigs].first&.at(1) || bf_info[:time_sigs].first&.at(1) || [4, 4])

    ticks_per_bar = (ppqn * num * (4.0 / den)).round
    beat_ms       = 60_000.0 / bpm
    sustain_min   = sustain_ms || (beat_ms * 1.1)

    bf_map  = build_pitch_map(bf_info[:notes], pitch_overrides)
    opp_map = build_pitch_map(opp_info[:notes], pitch_overrides)

    tagged = []
    bf_info[:notes].each  { |n| tagged << [:bf,  n, bf_map.fetch(n.pitch)] }
    opp_info[:notes].each { |n| tagged << [:opp, n, opp_map.fetch(n.pitch)] }

    max_bar = tagged.map { |_, n, _| n.start_tick / ticks_per_bar }.max || 0
    sections = []
    last_must_hit = false

    (0..max_bar).each do |bar|
      bar_items = tagged.select { |_, n, _| (n.start_tick / ticks_per_bar) == bar }
      bf_count  = bar_items.count { |role, _, _| role == :bf }
      opp_count = bar_items.count { |role, _, _| role == :opp }

      must_hit = if bf_count > opp_count
                   true
                 elsif opp_count > bf_count
                   false
                 else
                   last_must_hit
                 end
      last_must_hit = must_hit

      section_notes = bar_items.sort_by { |_, n, lane| [n.start_ms, lane] }.map do |role, n, lane|
        note_type = if must_hit
                      role == :bf ? lane : lane + 4
                    else
                      role == :opp ? lane : lane + 4
                    end
        dur = n.end_ms - n.start_ms
        note_len = dur >= sustain_min ? dur.round(1) : 0.0
        { noteTime: n.start_ms.round(1), noteType: note_type, noteLength: note_len }
      end

      sec = { mustHitSection: must_hit, sectionNotes: section_notes }
      sec[:bpm] = bpm.round(1) if bar.zero?
      sections << sec
    end

    { speed: speed.to_f, sections: sections }
  end

  def self.to_lua(chart)
    lines = ["-- Generated by mid2chart.rb", "return {", "\tspeed = #{chart[:speed]},"]
    chart[:sections].each_with_index do |sec, idx|
      lines << "\t{"
      lines << "\t\tmustHitSection = #{sec[:mustHitSection]},"
      lines << "\t\tbpm = #{sec[:bpm]}," if sec[:bpm]
      lines << "\t\tsectionNotes = {"
      sec[:sectionNotes].each_with_index do |n, j|
        comma = j < sec[:sectionNotes].size - 1 ? "," : ""
        lines << "\t\t\t{"
        lines << "\t\t\t\tnoteTime = #{n[:noteTime]},"
        lines << "\t\t\t\tnoteType = #{n[:noteType]},"
        lines << "\t\t\t\tnoteLength = #{n[:noteLength]}"
        lines << "\t\t\t}#{comma}"
      end
      lines << "\t\t}"
      lines << (idx < chart[:sections].size - 1 ? "\t}," : "\t}")
    end
    lines << "}"
    lines.join("\n")
  end
end

if __FILE__ == $PROGRAM_NAME
  require "optparse"
  require "fileutils"

  opts = { speed: 1.0, inspect: false, map: {} }
  parser = OptionParser.new do |o|
    o.banner = "Usage: ruby mid2chart.rb --bf ALTO.mid --opp TENOR.mid [options]"
    o.on("--bf PATH", "Boyfriend MIDI track") { |v| opts[:bf] = v }
    o.on("--opp PATH", "Opponent MIDI track") { |v| opts[:opp] = v }
    o.on("--speed N", Float, "Chart scroll speed (default: 1.0)") { |v| opts[:speed] = v }
    o.on("--sustain-ms N", Float, "Minimum note duration (ms) for hold notes") { |v| opts[:sustain_ms] = v }
    o.on("--map SPEC", "Explicit pitch:lane map, e.g. 55:0,60:1,62:2") do |v|
      v.split(",").each { |pair| p, l = pair.split(":").map(&:to_i); opts[:map][p] = l }
    end
    o.on("-o", "--out PATH", "Write Lua chart to file (default: stdout)") { |v| opts[:out] = v }
    o.on("--inspect", "Inspect MIDI files instead of generating Lua") { opts[:inspect] = true }
  end
  parser.parse!

  if opts[:inspect] || (!opts[:bf] && !opts[:opp])
    targets = ARGV.empty? ? [opts[:bf], opts[:opp]].compact : ARGV
    abort parser.help if targets.empty?
    targets.each do |path|
      info = Midi.extract_notes(Midi.parse_file(path))
      notes = info[:notes]
      pitches = notes.map(&:pitch)
      puts "=== #{File.basename(path)} ==="
      puts "  PPQN: #{info[:ppqn]} | Tempos: #{info[:tempos].inspect} | TimeSigs: #{info[:time_sigs].inspect}"
      puts "  Notes: #{notes.size} | Pitch range: #{pitches.min}..#{pitches.max} | Unique pitches: #{pitches.uniq.sort.inspect}"
      puts "  First 5 notes: #{notes.first(5).map { |n| [n.start_ms.round(1), (n.end_ms - n.start_ms).round(1), n.pitch] }.inspect}"
    end
  else
    abort parser.help unless opts[:bf] && opts[:opp]
    bf_info  = Midi.extract_notes(Midi.parse_file(opts[:bf]))
    opp_info = Midi.extract_notes(Midi.parse_file(opts[:opp]))
    chart    = ChartMatrix.translate(bf_info: bf_info, opp_info: opp_info, speed: opts[:speed], sustain_ms: opts[:sustain_ms], pitch_overrides: opts[:map])
    lua      = ChartMatrix.to_lua(chart)
    if opts[:out] then FileUtils.mkdir_p(File.dirname(opts[:out])); File.write(opts[:out], lua + "\n") else puts(lua) end
  end
end
