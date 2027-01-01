package main

import (
	"bytes"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// standIns puts shell scripts in place of the programs a release runs, alone on the
// PATH but for the shell's own, so no test can reach GitHub or itch.io. Each adds its
// arguments to a list, which is returned with the release they work on.
func standIns(t *testing.T, scripts map[string]string) (*release, *bytes.Buffer, func() string) {
	t.Helper()
	root, bin := t.TempDir(), t.TempDir()
	calls := filepath.Join(t.TempDir(), "calls")
	for name, script := range scripts {
		path := filepath.Join(bin, name)
		if strings.Contains(name, "/") {
			path = filepath.Join(root, name)
		}
		write(t, path, "#!/bin/sh\necho \"$(basename \"$0\") $*\" >> "+calls+"\n"+script+"\n", 0o755)
	}
	t.Setenv("PATH", bin+":/usr/bin:/bin")
	for _, name := range []string{"gh", "butler"} {
		if _, ok := scripts[name]; !ok {
			write(t, filepath.Join(bin, name), "#!/bin/sh\necho "+name+" shouldn\\'t run >&2\nexit 99\n", 0o755)
		}
	}
	out := &bytes.Buffer{}
	r := &release{project: &project{ctx: t.Context(), root: root, out: out, errOut: io.Discard}, version: "5.5.0"}
	return r, out, func() string {
		data, _ := os.ReadFile(calls)
		return string(data)
	}
}

func addFiles(t *testing.T, r *release) {
	for i, f := range releaseFiles {
		write(t, r.path("dist", f.dir, "spppd-5.5.0"+f.suffix), strings.Repeat("x", i+1), 0o644)
	}
}

func TestReleaseFiles(t *testing.T) {
	r, _, _ := standIns(t, nil)
	addFiles(t, r)
	if files, err := r.files(); err != nil || len(files) != 6 {
		t.Fatalf("%v, %v", files, err)
	}
	os.Remove(r.path("dist/spppd-5.5.0-android.apk"))
	os.Remove(r.path("dist/ios/spppd-5.5.0-ios-unsigned.ipa"))
	_, err := r.files()
	if err == nil || !strings.Contains(err.Error(), "android.apk, dist/ios/spppd-5.5.0-ios") {
		t.Errorf("should name both: %v", err)
	}
	write(t, r.path("dist/spppd-5.5.0-android.apk"), "", 0o644)
	if _, err := r.files(); err == nil {
		t.Error("took an empty file")
	}
}

func TestDownloads(t *testing.T) {
	r, _, _ := standIns(t, nil)
	write(t, r.path("site/src/downloads.json"), "old", 0o644)
	if r.downloads() == nil {
		t.Error("wrote sizes of files that aren't there")
	}
	addFiles(t, r)
	if err := r.downloads(); err != nil {
		t.Fatal(err)
	}
	got, _ := os.ReadFile(r.path("site/src/downloads.json"))
	want := `{"version":"5.5.0","bytes":{"spppd-5.5.0-win64.zip":1,"spppd-5.5.0-linux.AppImage":2,` +
		`"spppd-5.5.0-macos.zip":3,"spppd-5.5.0-android.apk":4,"spppd-5.5.0.love":5,"spppd-5.5.0-ios-unsigned.ipa":6}}` + "\n"
	if string(got) != want {
		t.Errorf("got %s", got)
	}
}

func TestItch(t *testing.T) {
	r, out, calls := standIns(t, map[string]string{"butler": "", "bin/itch-web": ""})
	if r.itch() == nil || calls() != "" {
		t.Errorf("started without the files: %s", calls())
	}
	addFiles(t, r)
	r.dryRun = true
	if err := r.itch(); err != nil || calls() != "" {
		t.Errorf("a dry run ran %q, %v", calls(), err)
	}
	if strings.Count(out.String(), "would run: butler push") != 5 {
		t.Errorf("a dry run said %s", out)
	}
	r.dryRun = false
	if err := r.itch(); err != nil {
		t.Fatal(err)
	}
	var lines strings.Builder
	lines.WriteString("itch-web 5.5.0 D-web.zip\n")
	for _, upload := range []string{"-web.zip G:html5", "-win64.zip G:windows-64", "-linux.AppImage G:linux",
		"-macos.zip G:mac", "-android.apk G:android"} {
		lines.WriteString("butler push D")
		lines.WriteString(upload)
		lines.WriteString(" --userversion 5.5.0\n")
	}
	want := strings.ReplaceAll(strings.ReplaceAll(lines.String(), "D-", r.path("dist/spppd-5.5.0-")), "G:", "vanillaiice/spppd:")
	if calls() != want {
		t.Errorf("ran\n%swant\n%s", calls(), want)
	}
}

func TestItchStopsAtAFailure(t *testing.T) {
	r, _, calls := standIns(t, map[string]string{"butler": `case "$2" in *linux*) exit 1;; esac`, "bin/itch-web": ""})
	addFiles(t, r)
	err := r.itch()
	if err == nil || !strings.Contains(err.Error(), "linux.AppImage didn't go up, 2 of 5 did") {
		t.Errorf("said %v", err)
	}
	if strings.Count(calls(), "butler") != 3 {
		t.Errorf("went on: %s", calls())
	}
}

// fakeGitHub has an old run, 7. One that's started, 8, shows up on the second look.
const fakeGitHub = `here=$(dirname "$0")
case "$1 $2" in
"workflow run") touch "$here/started";;
"run list")
  if [ -e "$here/listed" ]; then echo '[{"databaseId":8},{"databaseId":7}]'
  else echo '[{"databaseId":7}]'; [ -e "$here/started" ] && touch "$here/listed"; fi; exit 0;;
"run watch") exit ${WATCH:-0};;
"run download") echo app > "$7/$5";;
esac`

func TestIpa(t *testing.T) {
	defer func(a, b time.Duration) { runAppears, runPoll = a, b }(runAppears, runPoll)
	runAppears, runPoll = 5*time.Second, time.Millisecond
	r, _, calls := standIns(t, map[string]string{"gh": fakeGitHub})
	ipa := r.path("dist/ios/spppd-5.5.0-ios-unsigned.ipa")
	write(t, ipa, "old", 0o644)

	r.dryRun = true
	if err := r.ipa(""); err != nil || strings.Contains(calls(), "workflow run") {
		t.Errorf("a dry run ran %s, %v", calls(), err)
	}
	r.dryRun = false
	if err := r.ipa(""); err != nil {
		t.Fatal(err)
	}
	if data, _ := os.ReadFile(ipa); string(data) != "app\n" {
		t.Errorf("fetched %q", data)
	}
	if !strings.Contains(calls(), "gh workflow run ipa.yml --ref v5.5.0\n") || !strings.Contains(calls(), "gh run watch 8 ") {
		t.Errorf("ran %s", calls())
	}
	if left, _ := filepath.Glob(r.path("dist/ios/fetching-*")); left != nil {
		t.Errorf("left %s", left)
	}
}

func TestIpaFailures(t *testing.T) {
	defer func(a, b time.Duration) { runAppears, runPoll = a, b }(runAppears, runPoll)
	runAppears, runPoll = 50*time.Millisecond, time.Millisecond

	r, _, _ := standIns(t, map[string]string{"gh": fakeGitHub})
	ipa := r.path("dist/ios/spppd-5.5.0-ios-unsigned.ipa")
	write(t, ipa, "old", 0o644)
	runAppears = 5 * time.Second
	t.Setenv("WATCH", "1")
	if r.ipa("") == nil {
		t.Error("a failed build passed")
	}
	if data, _ := os.ReadFile(ipa); string(data) != "old" {
		t.Error("a failed build replaced the file")
	}

	runAppears = 50 * time.Millisecond
	r, _, calls := standIns(t, map[string]string{"gh": `[ "$1" = run ] && echo '[{"databaseId":7}]'; exit 0`})
	if r.ipa("") == nil || strings.Contains(calls(), "watch") {
		t.Errorf("took the old run for the new one: %s", calls())
	}
}
