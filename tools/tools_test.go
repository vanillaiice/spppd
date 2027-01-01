package main

import (
	"archive/zip"
	"bytes"
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func write(t *testing.T, path, text string, mode os.FileMode) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(text), mode); err != nil {
		t.Fatal(err)
	}
}

func TestZipRoundTrip(t *testing.T) {
	src, dir := t.TempDir(), t.TempDir()
	long := strings.Repeat("vroom ", 5000)
	write(t, filepath.Join(src, "app/run"), long, 0o755)
	write(t, filepath.Join(src, "app/.hidden"), "x", 0o644)
	write(t, filepath.Join(src, "app/empty"), "", 0o644)
	write(t, filepath.Join(src, "app/é.txt"), "accent", 0o644)
	write(t, filepath.Join(src, "left-out"), "no", 0o644)
	if err := os.Symlink("run", filepath.Join(src, "app/link")); err != nil {
		t.Fatal(err)
	}
	out := filepath.Join(dir, "out.zip")
	if err := writeZip(out, source{src, []string{"app"}}); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(out + ".part"); !os.IsNotExist(err) {
		t.Error("the unfinished file is still there")
	}

	archive, err := zip.OpenReader(out)
	if err != nil {
		t.Fatal(err)
	}
	defer archive.Close()
	var names []string
	for _, file := range archive.File {
		names = append(names, file.Name)
		if file.Flags&0x8 != 0 {
			t.Errorf("%s has its size after its data", file.Name)
		}
	}
	if got, want := strings.Join(names, " "), "app/ app/.hidden app/empty app/link app/run app/é.txt"; got != want {
		t.Errorf("packed %q, want %q", got, want)
	}

	back := filepath.Join(dir, "back")
	if err := unzip(out, back); err != nil {
		t.Fatal(err)
	}
	if data, _ := os.ReadFile(filepath.Join(back, "app/run")); string(data) != long {
		t.Error("run came back different")
	}
	if info, err := os.Stat(filepath.Join(back, "app/run")); err != nil || info.Mode().Perm() != 0o755 {
		t.Errorf("run isn't executable any more: %v %v", info, err)
	}
	if link, err := os.Readlink(filepath.Join(back, "app/link")); link != "run" {
		t.Errorf("link points at %q: %v", link, err)
	}
}

func TestZipRefusesTwoFilesWithOneName(t *testing.T) {
	a, b := t.TempDir(), t.TempDir()
	write(t, filepath.Join(a, "same"), "a", 0o644)
	write(t, filepath.Join(b, "same"), "b", 0o644)
	out := filepath.Join(t.TempDir(), "out.zip")
	if err := writeZip(out, source{a, nil}, source{b, nil}); err == nil {
		t.Error("packed both")
	}
	if _, err := os.Stat(out); !os.IsNotExist(err) {
		t.Error("left an archive behind")
	}
}

func TestUnzipStaysInItsFolder(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "bad.zip")
	file, err := os.Create(path)
	if err != nil {
		t.Fatal(err)
	}
	archive := zip.NewWriter(file)
	w, err := archive.Create("../escaped")
	if err != nil {
		t.Fatal(err)
	}
	io.WriteString(w, "out")
	archive.Close()
	file.Close()
	if err := unzip(path, filepath.Join(dir, "in")); err == nil {
		t.Error("unpacked it")
	}
	if _, err := os.Stat(filepath.Join(dir, "escaped")); !os.IsNotExist(err) {
		t.Error("wrote outside the folder")
	}
}

func TestPickTargets(t *testing.T) {
	for _, test := range []struct {
		names string
		reuse bool
		want  string
	}{
		{"win64", false, "zip win64"},
		{"macos linux macos", false, "zip linux macos"},
		{"all", false, "zip win64 linux macos"},
		{"all", true, "win64 linux macos"},
		{"linux", true, "linux"},
		{"", false, "error"},
		{"win32", false, "error"},
		{"zip", true, "error"},
	} {
		chosen, err := pickTargets(strings.Fields(test.names), test.reuse)
		var names []string
		for _, target := range chosen {
			names = append(names, target.name)
		}
		got := strings.Join(names, " ")
		if err != nil {
			got = "error"
		}
		if got != test.want {
			t.Errorf("%q (reuse %v) builds %q, want %q", test.names, test.reuse, got, test.want)
		}
	}
}

func TestReadVersion(t *testing.T) {
	root := t.TempDir()
	config := filepath.Join(root, "src/config.lua")
	write(t, config, "return {\n  VERSION = \"5.5.0\",\n  VERSION_CODE = 50500,\n  OLD_VERSION = \"1.0\",\n}\n", 0o644)
	if version, err := readVersion(root); version != "5.5.0" || err != nil {
		t.Errorf("read %q, %v", version, err)
	}
	write(t, config, "return {}\n", 0o644)
	if _, err := readVersion(root); err == nil {
		t.Error("made up a version")
	}
}

func TestFuseAppRun(t *testing.T) {
	out, err := fuseAppRun([]byte("#!/bin/sh\n#FUSE_PATH=\"$APPDIR/my_game.love\"\n#FUSE_PATH=\"$APPDIR/my_game\"\n"))
	if err != nil || !bytes.Contains(out, []byte("\nFUSE_PATH=\"$APPDIR/spppd.love\"\n")) {
		t.Errorf("%s, %v", out, err)
	}
	if _, err := fuseAppRun([]byte("#!/bin/sh\n")); err == nil {
		t.Error("took a launcher with no line to fill in")
	}
}

func TestDownloadChecksWhatItHas(t *testing.T) {
	dir := t.TempDir()
	write(t, filepath.Join(dir, "tool"), "hello", 0o755)
	good := download{file: "tool", sha256: "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"}
	if _, err := good.fetch(t.Context(), dir, io.Discard); err != nil {
		t.Error(err)
	}
	bad := download{file: "tool", sha256: "0000"}
	if _, err := bad.fetch(t.Context(), dir, io.Discard); err == nil {
		t.Error("used a file that isn't the pinned one")
	}
}

func TestDownloadStopsWhenAsked(t *testing.T) {
	asked, release := make(chan struct{}), make(chan struct{})
	server := httptest.NewServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {
		close(asked)
		<-release
	}))
	defer server.Close()
	defer close(release)
	ctx, cancel := context.WithCancel(t.Context())
	go func() {
		<-asked
		cancel()
	}()
	dir := t.TempDir()
	if _, err := (download{file: "tool", url: server.URL}).fetch(ctx, dir, io.Discard); !errors.Is(err, context.Canceled) {
		t.Errorf("should have stopped: %v", err)
	}
	if left, _ := os.ReadDir(dir); len(left) > 0 {
		t.Errorf("left %v", left)
	}
}

func TestCompareFlags(t *testing.T) {
	p := &project{ctx: t.Context(), root: t.TempDir(), out: io.Discard, errOut: io.Discard}
	for _, args := range []string{"", "songs", "sounds -sheet", "cars -sheet -test", "cars v5.4.0"} {
		if err := compareCommand(p, strings.Fields(args)); err == nil {
			t.Errorf("compare %s ran", args)
		}
	}
}
