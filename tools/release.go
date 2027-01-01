package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"time"
)

const releaseUsage = `usage: spppd release <what> [flags]

  check                       are this version's files all in dist/
  ipa  [-ref ref] [-dry-run]  the iPhone build, made on GitHub from the pushed tag
                              (or -ref, another tag or branch), into dist/ios/
  downloads                   the files' sizes for the website (site/src/downloads.json)
  itch [-dry-run]             the files and the browser demo to itch.io (butler login
                              first, and make web for the demo)

-dry-run says what would be started or uploaded, and does neither.
`

const itchGame = "vanillaiice/spppd"

// What a release is, in the order the site lists them. itch is the channel a file goes
// to there, whose name tells itch the platform.
var releaseFiles = []struct{ suffix, dir, itch string }{
	{"-win64.zip", "", "windows-64"},
	{"-linux.AppImage", "", "linux"},
	{"-macos.zip", "", "mac"},
	{"-android.apk", "", "android"},
	{".love", "", ""},
	{"-ios-unsigned.ipa", "ios", ""},
}

type release struct {
	*project
	version string
	dryRun  bool
}

func releaseCommand(p *project, args []string) error {
	what := ""
	if len(args) > 0 {
		what, args = args[0], args[1:]
	}
	r := &release{project: p}
	flags := flag.NewFlagSet("release "+what, flag.ContinueOnError)
	flags.SetOutput(p.errOut)
	flags.Usage = func() { fmt.Fprint(p.errOut, releaseUsage) }
	ref := ""
	var run func() error
	switch what {
	case "check":
		run = func() error {
			_, err := r.files()
			return err
		}
	case "ipa":
		flags.StringVar(&ref, "ref", "", "")
		flags.BoolVar(&r.dryRun, "dry-run", false, "")
		run = func() error { return r.ipa(ref) }
	case "downloads":
		run = r.downloads
	case "itch":
		flags.BoolVar(&r.dryRun, "dry-run", false, "")
		run = r.itch
	case "help", "-h", "-help", "--help":
		fmt.Fprint(p.out, releaseUsage)
		return nil
	default:
		fmt.Fprint(p.errOut, releaseUsage)
		return errUsage
	}
	if err := flags.Parse(args); err != nil {
		return flagError(err)
	}
	if flags.NArg() > 0 {
		return fmt.Errorf("release %s takes flags only, got %q", what, flags.Args())
	}
	var err error
	if r.version, err = readVersion(p.root); err != nil {
		return err
	}
	return run()
}

type releaseFile struct {
	name, path, itch string
	size             int64
}

// files is this version's release, or an error naming every file that's missing.
func (r *release) files() ([]releaseFile, error) {
	var files []releaseFile
	var missing []string
	for _, f := range releaseFiles {
		name := "spppd-" + r.version + f.suffix
		file := releaseFile{name: name, path: r.path("dist", f.dir, name), itch: f.itch}
		info, err := os.Stat(file.path)
		switch {
		case errors.Is(err, os.ErrNotExist):
			missing = append(missing, filepath.Join("dist", f.dir, name))
			continue
		case err != nil:
			return nil, err
		case !info.Mode().IsRegular() || info.Size() == 0:
			return nil, fmt.Errorf("%s isn't a file with anything in it", file.path)
		}
		file.size = info.Size()
		files = append(files, file)
	}
	if missing != nil {
		return nil, fmt.Errorf("missing: %s\nrun make zip win64 linux macos apk, and make ipa once the tag is pushed",
			strings.Join(missing, ", "))
	}
	return files, nil
}

// downloads writes what the site says of the files, which are on GitHub.
func (r *release) downloads() error {
	files, err := r.files()
	if err != nil {
		return err
	}
	// Older versions of the site served the files themselves.
	if err := removeAll(r.path("site", "public", "download")); err != nil {
		return err
	}
	// By hand, as a map would lose the order.
	var out bytes.Buffer
	fmt.Fprintf(&out, `{"version":%q,"bytes":{`, r.version)
	for i, file := range files {
		if i > 0 {
			out.WriteByte(',')
		}
		fmt.Fprintf(&out, "%q:%d", file.name, file.size)
	}
	out.WriteString("}}\n")
	return os.WriteFile(r.path("site", "src", "downloads.json"), out.Bytes(), 0o644)
}

// itch uploads the release, with the browser version as the demo played on the page
// before buying. Everything is checked before the first upload.
func (r *release) itch() error {
	files, err := r.files()
	if err != nil {
		return err
	}
	web := r.artifact("-web.zip")
	uploads := [][2]string{{web, "html5"}}
	for _, file := range files {
		if file.itch != "" {
			uploads = append(uploads, [2]string{file.path, file.itch})
		}
	}
	if r.dryRun {
		fmt.Fprintf(r.out, "would zip the browser version (site/public/play) into %s\n", web)
	} else {
		if _, err := exec.LookPath("butler"); err != nil {
			return fmt.Errorf("uploading to itch.io: %w", err)
		}
		if err := r.run(r.path("bin", "itch-web"), r.version, web); err != nil {
			return err
		}
	}
	for i, upload := range uploads {
		err := r.start("butler", "push", upload[0], itchGame+":"+upload[1], "--userversion", r.version)
		if err != nil {
			return fmt.Errorf("%s didn't go up, %d of %d did: %w", filepath.Base(upload[0]), i, len(uploads), err)
		}
	}
	return nil
}

// start runs something that changes things outside this machine, or only says it.
func (r *release) start(name string, args ...string) error {
	if r.dryRun {
		fmt.Fprintln(r.out, "would run:", name, strings.Join(args, " "))
		return nil
	}
	return r.run(name, args...)
}

func (r *release) artifact(suffix string) string {
	return r.path("dist", "spppd-"+r.version+suffix)
}

const ipaWorkflow = "ipa.yml"

// How long a new run has to show up in GitHub's list, and how often to look.
var runAppears, runPoll = time.Minute, 2 * time.Second

// ipa has the ipa workflow build the unsigned iPhone app on a GitHub macOS runner, and
// fetches it.
func (r *release) ipa(ref string) error {
	if ref == "" {
		ref = "v" + r.version
	}
	// What's there already, so the run started here isn't taken for an older one.
	before, err := r.ipaRuns(ref)
	if err != nil {
		return err
	}
	if err := r.start("gh", "workflow", "run", ipaWorkflow, "--ref", ref); err != nil {
		return fmt.Errorf("%w (is %s pushed?)", err, ref)
	}
	name := "spppd-" + r.version + "-ios-unsigned.ipa"
	if r.dryRun {
		fmt.Fprintf(r.out, "would wait for that run and fetch %s into dist/ios\n", name)
		return nil
	}
	id, err := r.newRun(ref, before)
	if err != nil {
		return err
	}
	if err := r.run("gh", "run", "watch", id, "--exit-status", "--interval", "30"); err != nil {
		return fmt.Errorf("run %s: %w", id, err)
	}
	// Beside where it goes, so a download cut short never has its name.
	dir := r.path("dist", "ios")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	part, err := os.MkdirTemp(dir, "fetching-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(part)
	if err := r.run("gh", "run", "download", id, "-n", name, "-D", part); err != nil {
		return fmt.Errorf("run %s has no %s to fetch, is %s this version?: %w", id, name, ref, err)
	}
	return os.Rename(filepath.Join(part, name), filepath.Join(dir, name))
}

// ipaRuns is the ids of the newest runs of the workflow on ref, newest first.
func (r *release) ipaRuns(ref string) ([]string, error) {
	cmd := r.command("gh", "run", "list", "--workflow", ipaWorkflow, "--branch", ref,
		"--event", "workflow_dispatch", "-L", "20", "--json", "databaseId")
	cmd.Stdout = nil
	out, err := cmd.Output()
	if err != nil {
		return nil, fmt.Errorf("gh run list: %w", err)
	}
	var runs []struct{ DatabaseID json.Number }
	if err := json.Unmarshal(out, &runs); err != nil {
		return nil, fmt.Errorf("gh run list: %w", err)
	}
	var ids []string
	for _, run := range runs {
		ids = append(ids, run.DatabaseID.String())
	}
	return ids, nil
}

// newRun waits for a run on ref that wasn't there before.
func (r *release) newRun(ref string, before []string) (string, error) {
	deadline := time.Now().Add(runAppears)
	for {
		ids, err := r.ipaRuns(ref)
		if err != nil {
			return "", err
		}
		for _, id := range ids {
			if !slices.Contains(before, id) {
				return id, nil
			}
		}
		if time.Now().After(deadline) {
			return "", fmt.Errorf("the run on %s never showed up: see gh run list --workflow %s", ref, ipaWorkflow)
		}
		select {
		case <-r.ctx.Done():
			return "", r.ctx.Err()
		case <-time.After(runPoll):
		}
	}
}
