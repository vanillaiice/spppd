package main

import (
	"compress/zlib"
	"encoding/binary"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
)

// logVerb is one thing spppd log does, and the flags it takes: one it doesn't take
// is refused rather than ignored.
type logVerb struct {
	name, help string
	flags      []string
	run        func(p *project, o logOptions) error
}

type logOptions struct {
	file, out, only, by, match, ref string
}

var logFlags = map[string]string{
	"file":  "the log to read; the newest if left out",
	"out":   "the file to write; beside the log if left out",
	"only":  "also list each event of these `kinds`, like wreck,mark",
	"by":    "colour the lap by `speed or slide`",
	"match": "every log with this `text` in its name, instead of one",
	"ref":   "the git `revision` to play it with, or working-tree; the one that recorded it if left out",
}

// The reading is done in Lua, by tests/racelog.lua.
var logVerbs = []logVerb{
	{"record", "play the game with every race logged", nil, func(p *project, o logOptions) error {
		return p.runLove([]string{"SPPPD_RACELOG=full"})
	}},
	{"list", "the logs, newest last", nil, func(p *project, o logOptions) error {
		return p.runLove(nil, "--racelog", "list")
	}},
	{"report", "every slide in a log: speed, angle, hands, how it ended", []string{"file"}, func(p *project, o logOptions) error {
		return p.runLove(nil, "--racelog", "report", o.file)
	}},
	{"events", "a log's events, counted", []string{"file", "only"}, func(p *project, o logOptions) error {
		return p.runLove([]string{"FILTER=" + o.only}, "--racelog", "events", o.file)
	}},
	{"csv", "a log's steps as CSV, for training", []string{"file", "out"}, func(p *project, o logOptions) error {
		return p.runLove(nil, "--racelog", "csv", o.file, o.out)
	}},
	{"art", "the lap drawn on its track, as SVG", []string{"file", "out", "by"}, func(p *project, o logOptions) error {
		if !slices.Contains([]string{"", "speed", "slide"}, o.by) {
			return fmt.Errorf("-by takes speed or slide, not %q", o.by)
		}
		return p.runLove([]string{"SPPPD_ART=" + o.by}, "--racelog", "svg", o.file, o.out)
	}},
	{"swap", "a log's hands on every car", []string{"file", "match"}, func(p *project, o logOptions) error {
		if o.file != "" && o.match != "" {
			return errors.New("-file is one log and -match many: give one of them")
		}
		return p.runLove([]string{"SPPPD_SWAP_MATCH=" + o.match}, "--racelog", "swap", o.file)
	}},
	{"replay", "watch a race again, in the version that recorded it", []string{"file", "ref"}, (*project).replay},
}

func logUsage(w io.Writer) {
	fmt.Fprint(w, "usage: spppd log <what> [flags]\n\n")
	for _, v := range logVerbs {
		takes := ""
		for _, name := range v.flags {
			takes += " -" + name
		}
		fmt.Fprintf(w, "  %-7s %s\n", v.name, v.help)
		if takes != "" {
			fmt.Fprintf(w, "         %s\n", takes)
		}
	}
	fmt.Fprint(w, "\nWith no -file, they read the newest log. spppd log <what> -h explains its flags.\n")
}

func logCommand(p *project, args []string) error {
	if len(args) == 0 {
		logUsage(p.errOut)
		return errUsage
	}
	if slices.Contains([]string{"help", "-h", "-help", "--help"}, args[0]) {
		logUsage(p.out)
		return nil
	}
	i := slices.IndexFunc(logVerbs, func(v logVerb) bool { return v.name == args[0] })
	if i < 0 {
		logUsage(p.errOut)
		return fmt.Errorf("unknown log command %q", args[0])
	}
	verb := logVerbs[i]
	o, err := verb.parse(args[1:], p.errOut)
	if err != nil {
		return flagError(err)
	}
	// The game runs in the repository, and may be given a path from elsewhere.
	if o.file, err = absolute(o.file); err != nil {
		return err
	}
	if o.out, err = absolute(o.out); err != nil {
		return err
	}
	if o.file != "" {
		if info, err := os.Stat(o.file); err != nil {
			return err
		} else if !info.Mode().IsRegular() {
			return fmt.Errorf("%s isn't a race log", o.file)
		}
	}
	return verb.run(p, o)
}

func (v logVerb) parse(args []string, errOut io.Writer) (logOptions, error) {
	var o logOptions
	flags := flag.NewFlagSet("log "+v.name, flag.ContinueOnError)
	flags.SetOutput(errOut)
	fields := map[string]*string{
		"file": &o.file, "out": &o.out, "only": &o.only, "by": &o.by, "match": &o.match, "ref": &o.ref,
	}
	for _, name := range v.flags {
		flags.StringVar(fields[name], name, "", logFlags[name])
	}
	if err := flags.Parse(args); err != nil {
		return o, err
	}
	if flags.NArg() > 0 {
		err := fmt.Errorf("log %s takes flags only, got %q", v.name, flags.Args())
		fmt.Fprintln(errOut, "spppd:", err)
		return o, err
	}
	return o, nil
}

func absolute(path string) (string, error) {
	if path == "" {
		return "", nil
	}
	// A shell leaves the ~ of make's LOG=~/race.slog as it is.
	if rest, ok := strings.CutPrefix(path, "~/"); ok {
		home, err := os.UserHomeDir()
		if err != nil {
			return "", err
		}
		return filepath.Join(home, rest), nil
	}
	return filepath.Abs(path)
}

func (p *project) runLove(env []string, args ...string) error {
	cmd, err := p.loveCommand(env, args...)
	if err != nil {
		return err
	}
	return p.runCmd(cmd)
}

// replay plays a log back in the game as it was when it recorded it, since a log's
// steps only mean what they did on that version's tracks and cars.
func (p *project) replay(o logOptions) error {
	path := o.file
	if path == "" {
		var err error
		if path, err = newestLog(); err != nil {
			return err
		}
	}
	ref := o.ref
	if ref == "" {
		var err error
		if ref, err = recordedRef(path); err != nil {
			return fmt.Errorf("%s: %w", path, err)
		}
	}
	env := []string{"SPPPD_LOG=" + path}
	if ref == "working-tree" {
		fmt.Fprintf(p.out, "Replaying %s with the working tree\n", filepath.Base(path))
		return p.runLove(env, "--visual", "replay")
	}

	commit, err := p.git("rev-parse", "--verify", "--quiet", "--end-of-options", ref+"^{commit}")
	if err != nil {
		return fmt.Errorf("revision %s isn't in this repository: pick another with -ref", ref)
	}
	if _, err := p.git("cat-file", "-e", commit+":tests/replay.lua"); err != nil {
		return fmt.Errorf("revision %s has no replay viewer: pick another with -ref", ref)
	}
	label := commit[:12]
	if ref != commit {
		label = fmt.Sprintf("%s (%s)", strings.TrimPrefix(ref, "refs/tags/"), label)
	}
	fmt.Fprintf(p.out, "Replaying %s with %s\n", filepath.Base(path), label)

	dir, err := os.MkdirTemp("", "spppd-replay-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(dir)
	archive, game := filepath.Join(dir, "game.zip"), filepath.Join(dir, "game")
	if _, err := p.git("archive", "--format=zip", "-0", "-o", archive, commit,
		"main.lua", "conf.lua", "src", "assets", "tests"); err != nil {
		return err
	}
	if err := unzip(archive, game); err != nil {
		return err
	}
	if err := os.Remove(archive); err != nil {
		return err
	}
	cmd, err := p.loveCommand(env, "--visual", "replay")
	if err != nil {
		return err
	}
	cmd.Dir = game
	return p.runCmd(cmd)
}

func (p *project) git(args ...string) (string, error) {
	cmd := p.command("git", args...)
	cmd.Stdout, cmd.Stderr = nil, nil
	out, err := cmd.Output()
	if err != nil {
		var exit *exec.ExitError
		if errors.As(err, &exit) && len(exit.Stderr) > 0 {
			err = errors.New(strings.TrimSpace(string(exit.Stderr)))
		}
		return "", fmt.Errorf("git %s: %w", args[0], err)
	}
	return strings.TrimSpace(string(out)), nil
}

// newestLog is the last in the game's save folder. Their names start with the time.
func newestLog() (string, error) {
	data := os.Getenv("XDG_DATA_HOME")
	if data == "" {
		home, err := os.UserHomeDir()
		if err != nil {
			return "", err
		}
		data = filepath.Join(home, ".local", "share")
	}
	dir := filepath.Join(data, "love", "spppd", "racelogs")
	entries, err := os.ReadDir(dir)
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		return "", err
	}
	for _, entry := range slices.Backward(entries) {
		if entry.Type().IsRegular() && filepath.Ext(entry.Name()) == ".slog" {
			return filepath.Join(dir, entry.Name()), nil
		}
	}
	return "", fmt.Errorf("no race logs in %s: name one with -file", dir)
}

var (
	commitName  = regexp.MustCompile(`^[0-9a-fA-F]{7,64}$`)
	releaseName = regexp.MustCompile(`^\d+\.\d+\.\d+$`)
)

// A log's first frame is its header and a few seconds of driving, well under this.
const maxFrame = 64 << 20

// recordedRef is the revision a log says it was recorded with: its commit, or for a
// release build, which has none, the release's tag. src/race_log.lua writes the
// header in the first frame: its length, then that much zlib.
func recordedRef(path string) (string, error) {
	file, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer file.Close()
	var size uint32
	if err := binary.Read(file, binary.LittleEndian, &size); err != nil {
		return "", errors.New("incomplete race log")
	}
	frame, err := zlib.NewReader(io.LimitReader(file, int64(size)))
	if err != nil {
		return "", fmt.Errorf("not a race log: %w", err)
	}
	text, err := io.ReadAll(io.LimitReader(frame, maxFrame))
	if err != nil {
		return "", fmt.Errorf("incomplete race log header: %w", err)
	}
	lines := strings.SplitN(string(text), "\n", 3)
	if len(lines) < 2 || !strings.HasPrefix(lines[0], "#SPPPDLOG ") || !strings.HasPrefix(lines[1], "H ") {
		return "", errors.New("missing race log header")
	}
	var header struct{ Commit, Game any }
	if err := json.Unmarshal([]byte(lines[1][2:]), &header); err != nil {
		return "", fmt.Errorf("race log header: %w", err)
	}
	if commit, ok := header.Commit.(string); ok && commitName.MatchString(commit) {
		return commit, nil
	}
	if version, ok := header.Game.(string); ok && releaseName.MatchString(version) {
		return "refs/tags/v" + version, nil
	}
	return "", errors.New("it doesn't say what recorded it: pick a revision with -ref")
}
