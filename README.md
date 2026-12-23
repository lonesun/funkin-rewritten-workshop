# `funkin-rewritten-workshop`

This is a companion repo for [`funkin-rewritten`](https://github.com/htv04/funkin-rewritten). It provides tools for prototyping and creating levels for the game in a music-composer-friendly way.

## Getting started

Right now, `cli.rb` acts as the main entry point for compiling FNF levels and their audio files. It pulls in `mid2chart.rb` and `opus2vorbis.rb` to handle MIDI-to-chart conversion and audio encoding, respectively, allowing you to quickly turn your compositions into playable levels. Although, this setup is still in its early stages, so the repo isn't exactly "plug-and-play" yet; it currently only automates the process of converting MIDI files to chart files and encoding audio to the required format, but `funkin-rewritten` also requires manual integration of these assets into the game.

**Prerequisites:** [**Ruby**](https://www.ruby-lang.org/en/documentation/installation/) needs to be installed, and [`ffmpeg`](https://ffmpeg.org/download.html) / [`ffprobe`](https://ffmpeg.org/ffprobe.html) for Ogg Vorbis audio conversion. (Note: `ffprobe` comes bundled with `ffmpeg`.)

## Usage

Run from the workspace root:

```bash
# Inspect a MIDI file
ruby workshop/cli.rb inspect <input_midi_file>

# Compile a chart from MIDI tracks for Boyfriend and his opponent
ruby workshop/cli.rb chart --bf <midi_boyfriend_track> --opp <midi_opponent_track> -o <output_chart_file>

# Encode an audio file to the required format (Ogg Vorbis)
ruby workshop/cli.rb audio path/to/funkin-rewritten/src/love/music/<week_<week_number>>/*.ogg

# Run both in one shot
ruby workshop/cli.rb build \
    --bf <midi_boyfriend_track> \
    --opp <midi_opponent_track> \
    -o path/to/funkin-rewritten/src/love/charts/<week_<week_number>>/<song_name>.lua \
    --audio \
        path/to/funkin-rewritten/src/love/music/<week_<week_number>>/<song_name>-inst.ogg \
        path/to/funkin-rewritten/src/love/music/<week_<week_number>>/<song_name>-voices.ogg
```

I know that those are pretty intimidatingly long commands, so they'll be streamlined in future to make the workflow more user-friendly and efficient. Most likely, that is where the Rust implementation of the tools will come into play, providing faster and more integrated handling of MIDI-to-chart conversion and audio encoding with some kind of visual interface. But, that's a matter for later.

## Wiring up a level

Once you have your chart and audio files ready, you'll need to integrate them into `funkin-rewritten`. This involves placing the chart file in the appropriate `charts` directory and the audio files in the corresponding `music` directory for the week you're working on. Don't forget about the `sprites` AND `weeks` directories! (There are also the `images` and `sounds` directories to consider for any custom visuals or sound effects, but `charts`, `music`, `sprites`, and `weeks` are the core directories you'll be working with most frequently.)

The file paths used in the commands above reflect this structure, ensuring that the game can locate and use your custom content correctly. That's why the commands above specify the full paths within the `funkin-rewritten` project structure.

Note that `weeks/*.lua` appends the selected difficulty suffix (`-easy`, `""`, or `-hard`) when loading chart files, so a single `<song_name>.lua` corresponds to **Normal** difficulty unless you also generate `<song_name>-easy.lua` and `<song_name>-hard.lua`.

### Example file layout

```plaintext
path/to/funkin-rewritten/
├── src/
│   └── love/
│       ├── charts/
│       │   └── <week_<week_number>>/
│       │       └── <song_name>.lua
│       ├── images/
│       │   ├── dds/ # DDS image files (for Don't Dare Sweat about it lol (jk, there's lots to sweat about))
│       │   └── png/
│       │       └── <week_<week_number>>/
│       │           ├── <image_files>.png
│       │           └── <image_files>.png
│       ├── music/
│       │   └── <week_<week_number>>/
│       │       ├── <song_name>-inst.ogg
│       │       └── <song_name>-voices.ogg
│       │── sounds/
│       │   └── <week_<week_number>>/
│       │       └── <sound_files>.ogg # any special sound effects for that Week
│       │── sprites/
│       │   └── <week_<week_number>>/
│       │
│       └── weeks/
│           └── <week_<week_number>>.lua
└── Makefile
```

## Last mile

After all of your chart and audio files are in place, along with any necessary images, sounds, and sprites, you'll need to ensure that the game's `main.lua` and `menu.lua` correctly reference your new content:

In `src/love/main.lua`, you'll find a section where the weeks are loaded into the game. This is where you'll add a reference to your new week. For example:

```lua
	weekData = {
		require "weeks.tutorial",
		require "weeks.your_week_here",
		require "weeks.week1",
		require "weeks.week2",
		require "weeks.week3",
		require "weeks.week4",
		require "weeks.week5",
		require "weeks.week6"
	}
```
    
The `weekMeta` table has to line up by index with `weekData` in `main.lua`, pairing each week's display name with its list of songs:

```lua
local weekMeta = {
	{
		"Tutorial",
		{
			"Tutorial"
		}
	},
	{
		"Your Week Here",
		{
			"Your Song",
            "Another Song"
		}
	},
    {
        "Your Other Week Here (You Creative Person, You)",
        {
            "Your Other Album's Song",
            "Your Other Album's ANOTHER Song (Sheesh, again!)"
        }
    },
	{
		"Week 1",
		{
			"Bopeebo",
			"Fresh",
			"Dadbattle"
		}
	},
	-- and so on.
}
```

It's a lot to keep track of, I know, which is why future updates to the repo will aim to simplify this process, potentially by automating the inclusion of new weeks in both `main.lua` and `menu.lua`.

The maintainer of the project -- me -- likes coding, but he also wants to be able to focus on the musical side of things. The eventual idea is that, whether you are a digital audio workstation enthusiast (FL Studio, Ableton, etc.) or a "classical" composer (MuseScore, Dorico, Sibelius, etc.), the process of adding new weeks to the game will be as seamless and automated as possible so that everyone can just have fun, make music, and enjoy the game without worrying about the technical details.

Happy charting and composing! `(ﾉ◕ヮ◕)ﾉ*:･ﾟ✧`
