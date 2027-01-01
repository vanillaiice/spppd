package main

import (
	"errors"
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"slices"
)

const compareUsage = `usage: spppd compare <what> [flags]

  sounds [-base ref]                the sounds side by side, TAB for old against new
  cars   [-base ref] [-sheet|-test] the cars side by side

The working tree against -base, any git revision: where this branch left master if
left out. The old version's Lua runs too, so use revisions you trust.
`

// oldFile is a file taken from the old version, and what the bench calls it.
type oldFile struct {
	path, as string
	optional bool // older versions haven't got it
}

func compareCommand(p *project, args []string) error {
	what := ""
	if len(args) > 0 {
		what, args = args[0], args[1:]
	}
	flags := flag.NewFlagSet("compare "+what, flag.ContinueOnError)
	flags.SetOutput(p.errOut)
	flags.Usage = func() { fmt.Fprint(p.errOut, compareUsage) }
	base := flags.String("base", "", "")
	var sheet, test bool
	switch what {
	case "sounds":
	case "cars":
		flags.BoolVar(&sheet, "sheet", false, "")
		flags.BoolVar(&test, "test", false, "")
	case "help", "-h", "-help", "--help":
		fmt.Fprint(p.out, compareUsage)
		return nil
	default:
		fmt.Fprint(p.errOut, compareUsage)
		return errUsage
	}
	if err := flags.Parse(args); err != nil {
		return flagError(err)
	}
	if flags.NArg() > 0 {
		return fmt.Errorf("compare %s takes flags only, got %q", what, flags.Args())
	}
	if sheet && test {
		return errors.New("-sheet and -test don't go together")
	}

	if what == "sounds" {
		return p.compareWith(*base, "LISTEN", []oldFile{
			{"src/audio.lua", "audio.lua", false},
			{"src/entities/vehicles/4wd_monster.lua", "monster.lua", true},
		}, func(env []string) error {
			return p.runLove(env, "--visual", "listen")
		})
	}
	return p.compareWith(*base, "GARAGE", []oldFile{
		{"src/render/car_plans.lua", "car_plans.lua", false},
		{"src/render/car_sprites.lua", "car_sprites.lua", false},
		{"src/render/car_damage.lua", "car_damage.lua", false},
		{"src/render/car_view.lua", "car_view.lua", false},
		{"src/render/car_look.lua", "car_look.lua", true},
	}, func(env []string) error {
		switch {
		case sheet:
			dir := p.path("dist", "garage")
			if err := os.MkdirAll(dir, 0o755); err != nil {
				return err
			}
			env = append(env, "SPPPD_GARAGE_OUTPUT="+dir)
		case test:
			line, err := p.love("--visual", "garage")
			if err != nil {
				return err
			}
			cmd := p.command(p.path("bin", "hidden-display"), line...)
			cmd.Env = slices.Concat(cmd.Env, env, []string{"SPPPD_GARAGE_TEST=1"})
			return p.runCmd(cmd)
		}
		return p.runLove(env, "--visual", "garage")
	})
}

// compareWith puts the old version's files in a folder of their own, for the bench
// to find through SPPPD_<bench>_DIR, and removes them when it's done.
func (p *project) compareWith(ref, bench string, files []oldFile, run func(env []string) error) error {
	commit, err := p.resolve(ref)
	if err != nil {
		return err
	}
	short, err := p.git("rev-parse", "--short", commit)
	if err != nil {
		return err
	}
	dir, err := os.MkdirTemp("", "spppd-old-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(dir)
	for _, file := range files {
		name := commit + ":" + file.path
		if _, err := p.git("cat-file", "-e", name); err != nil {
			if file.optional {
				continue
			}
			return fmt.Errorf("%s has no %s: pick a later -base", short, file.path)
		}
		data, err := p.gitOutput("cat-file", "blob", name)
		if err != nil {
			return err
		}
		if err := os.WriteFile(filepath.Join(dir, file.as), data, 0o644); err != nil {
			return err
		}
	}
	return run([]string{"SPPPD_" + bench + "_DIR=" + dir, "SPPPD_" + bench + "_REF=" + short})
}
