package main

import (
	"bytes"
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
	"time"
)

// What goes into the .love. Tests stay out.
var gameFiles = []string{"main.lua", "conf.lua", "LICENSE", "CHANGELOG.md", "assets", "src"}

type target struct {
	name, help string
	build      func(*builder) error
}

// targets in the order they're built: zip first, since the others pack it.
var targets = []target{
	{"zip", "the .love, which every other build packs", (*builder).love},
	{"win64", "the Windows zip", (*builder).win64},
	{"linux", "the AppImage", (*builder).linux},
	{"macos", "the macOS app, unsigned", (*builder).macos},
}

// builder packs one version of the game into dist/.
type builder struct {
	root, version string
	out           io.Writer // what the builds say
	errOut        io.Writer // and the tools they run
}

func buildCommand(args []string, stdout, stderr io.Writer) error {
	flags := flag.NewFlagSet("build", flag.ContinueOnError)
	flags.SetOutput(stderr)
	reuse := flags.Bool("reuse-love", false, "pack the .love already in dist/ instead of making it again")
	flags.Usage = func() {
		fmt.Fprintln(stderr, "usage: spppd build [-reuse-love] <target>...")
		fmt.Fprintln(stderr)
		for _, t := range targets {
			fmt.Fprintf(stderr, "  %-8s %s\n", t.name, t.help)
		}
		fmt.Fprintf(stderr, "  %-8s all of them\n\n", "all")
		flags.PrintDefaults()
	}
	if err := flags.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			return nil
		}
		return errUsage
	}
	chosen, err := pickTargets(flags.Args(), *reuse)
	if err != nil {
		return err
	}

	root, err := findRoot()
	if err != nil {
		return err
	}
	version, err := readVersion(root)
	if err != nil {
		return err
	}
	b := &builder{root: root, version: version, out: stdout, errOut: stderr}
	if *reuse {
		if _, err := os.Stat(b.artifact(".love")); err != nil {
			return fmt.Errorf("no .love to reuse: %w", err)
		}
	}
	for _, t := range chosen {
		start := time.Now()
		if err := t.build(b); err != nil {
			return fmt.Errorf("%s: %w", t.name, err)
		}
		fmt.Fprintf(stdout, "%s: done in %.1f s\n", t.name, time.Since(start).Seconds())
	}
	return nil
}

// pickTargets checks every name before anything is built, and adds the .love the
// others need, once.
func pickTargets(names []string, reuseLove bool) ([]target, error) {
	if len(names) == 0 {
		return nil, errors.New("say what to build: zip, win64, linux, macos or all")
	}
	want := map[string]bool{"zip": !reuseLove}
	for _, name := range names {
		if name == "all" {
			for _, t := range targets {
				if t.name != "zip" {
					want[t.name] = true
				}
			}
			continue
		}
		if !slices.ContainsFunc(targets, func(t target) bool { return t.name == name }) {
			return nil, fmt.Errorf("unknown target %q: there's zip, win64, linux, macos and all", name)
		}
		if name == "zip" && reuseLove {
			return nil, errors.New("-reuse-love can't go with zip, which makes the .love")
		}
		want[name] = true
	}
	var chosen []target
	for _, t := range targets {
		if want[t.name] {
			chosen = append(chosen, t)
		}
	}
	return chosen, nil
}

var versionLine = regexp.MustCompile(`(?m)^\s*VERSION = "([0-9A-Za-z.+-]+)"`)

func readVersion(root string) (string, error) {
	path := filepath.Join(root, "src", "config.lua")
	data, err := os.ReadFile(path)
	if err != nil {
		return "", err
	}
	m := versionLine.FindSubmatch(data)
	if m == nil {
		return "", fmt.Errorf("no VERSION in %s", path)
	}
	return string(m[1]), nil
}

// path is a file of the repository.
func (b *builder) path(parts ...string) string {
	return filepath.Join(append([]string{b.root}, parts...)...)
}

// artifact is a file this version ships: dist/spppd-<version><suffix>.
func (b *builder) artifact(suffix string) string {
	return b.path("dist", "spppd-"+b.version+suffix)
}

// command prepares a program to run in the repository, with LOVE set as the
// Makefile does, for bin/bake.
func (b *builder) command(name string, args ...string) *exec.Cmd {
	cmd := exec.Command(name, args...)
	cmd.Dir = b.root
	cmd.Stdout, cmd.Stderr = b.out, b.errOut
	cmd.Env = os.Environ()
	if os.Getenv("LOVE") == "" {
		cmd.Env = append(cmd.Env, "LOVE="+b.path("bin", "love12"))
	}
	return cmd
}

func (b *builder) run(name string, args ...string) error {
	if err := b.command(name, args...).Run(); err != nil {
		return fmt.Errorf("%s: %w", filepath.Base(name), err)
	}
	return nil
}

// fetchLove is the folder holding one of the pinned LÖVE 12 builds.
func (b *builder) fetchLove(name string) (string, error) {
	cmd := b.command(b.path("bin", "love12"), "--fetch", name)
	cmd.Stdout = nil
	out, err := cmd.Output()
	if err != nil {
		return "", fmt.Errorf("fetching LÖVE (%s): %w", name, err)
	}
	return strings.TrimSpace(string(out)), nil
}

// love packs the game with what bin/bake makes: what a first launch would (sounds,
// songs, textures, car sprites), so every build ships it made.
func (b *builder) love() error {
	out := b.artifact(".love")
	if err := os.MkdirAll(b.path("dist"), 0o755); err != nil {
		return err
	}
	// Gone before anything can fail, so an old one is never taken for this one.
	if err := removeAll(out); err != nil {
		return err
	}
	baked := b.path("dist", "baked")
	if err := b.run(b.path("bin", "bake"), baked); err != nil {
		return err
	}
	return writeZip(out, source{b.root, gameFiles}, source{baked, nil})
}

// win64 is LÖVE's Windows build with the game on the end of its exe. LÖVE 12 has no
// 32-bit one.
func (b *builder) win64() error {
	dir, work, out := b.path("dist", "win64"), b.path("dist", "love-win64"), b.artifact("-win64.zip")
	if err := freshDir(dir, out, work); err != nil {
		return err
	}
	defer os.RemoveAll(work)
	src, err := b.fetchLove("love-windows-x64")
	if err != nil {
		return err
	}
	if err := unzip(filepath.Join(src, "love-12.0-win64.zip"), work); err != nil {
		return err
	}
	love := filepath.Join(work, "love-12.0-win64")
	for _, pattern := range []string{"*.dll", "*.ico"} {
		files, err := filepath.Glob(filepath.Join(love, pattern))
		if err != nil {
			return err
		}
		if len(files) == 0 {
			return fmt.Errorf("LÖVE's Windows build has no %s", pattern)
		}
		for _, file := range files {
			if err := copyFile(file, filepath.Join(dir, filepath.Base(file))); err != nil {
				return err
			}
		}
	}
	exe := filepath.Join(love, "love.exe")
	if err := b.run(b.path("bin", "win-icon"), exe, b.path("icons", "spppd.ico")); err != nil {
		return err
	}
	if err := joinFiles(filepath.Join(dir, "spppd.exe"), exe, b.artifact(".love")); err != nil {
		return err
	}
	if err := copyFile(filepath.Join(love, "license.txt"), filepath.Join(dir, "love-license.txt")); err != nil {
		return err
	}
	if err := copyFile(b.path("LICENSE"), filepath.Join(dir, "LICENSE.txt")); err != nil {
		return err
	}
	if err := b.copyFontLicences(dir); err != nil {
		return err
	}
	return writeZip(out, source{dir, nil})
}

// Both pinned. Without a runtime, the part of an AppImage that runs it, appimagetool
// fetches the newest from GitHub on every build.
var (
	appimagetool = download{
		file:   "appimagetool-1.9.1-x86_64.AppImage",
		url:    "https://github.com/AppImage/appimagetool/releases/download/1.9.1/appimagetool-x86_64.AppImage",
		sha256: "ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0",
	}
	appimageRuntime = download{
		file:   "appimage-runtime-20251108-x86_64",
		url:    "https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64",
		sha256: "2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d",
	}
)

const desktopEntry = `[Desktop Entry]
Name=SPPPD
Comment=Top-down arcade racing
Exec=spppd
Type=Application
Categories=Game;
Terminal=false
Icon=spppd
`

// linux is one file that runs on most desktops: LÖVE's AppImage with the game inside.
func (b *builder) linux() error {
	dir, out := b.path("dist", "linux"), b.artifact("-linux.AppImage")
	if err := freshDir(dir, out); err != nil {
		return err
	}
	tool, err := appimagetool.fetch(b.path("love-binaries"), b.out)
	if err != nil {
		return err
	}
	runtime, err := appimageRuntime.fetch(b.path("love-binaries"), b.out)
	if err != nil {
		return err
	}
	// Running it once unpacks it.
	unpack := b.command(b.path("bin", "love12"), "--version")
	unpack.Stdout = nil
	if err := unpack.Run(); err != nil {
		return fmt.Errorf("unpacking LÖVE: %w", err)
	}
	src, err := b.fetchLove("love-linux-X64.AppImage")
	if err != nil {
		return err
	}
	app := filepath.Join(dir, "SPPPD.AppDir")
	if err := copyTree(filepath.Join(src, "squashfs-root"), app); err != nil {
		return err
	}
	if err := copyFile(b.artifact(".love"), filepath.Join(app, "spppd.love")); err != nil {
		return err
	}
	if err := editFile(filepath.Join(app, "AppRun"), fuseAppRun); err != nil {
		return err
	}
	for _, name := range []string{"love.desktop", "love.svg", ".DirIcon"} {
		if err := removeAll(filepath.Join(app, name)); err != nil {
			return err
		}
	}
	if err := copyFile(b.path("assets", "icon.png"), filepath.Join(app, "spppd.png")); err != nil {
		return err
	}
	if err := os.WriteFile(filepath.Join(app, "spppd.desktop"), []byte(desktopEntry), 0o644); err != nil {
		return err
	}
	if err := copyFile(b.path("LICENSE"), filepath.Join(app, "LICENSE")); err != nil {
		return err
	}
	if err := b.copyFontLicences(app); err != nil {
		return err
	}
	// Its report is long, so it's only shown when it fails.
	pack := b.command(tool, "--no-appstream", "--runtime-file", runtime, app, out)
	pack.Env = append(pack.Env, "APPIMAGE_EXTRACT_AND_RUN=1", "ARCH=x86_64")
	pack.Stdout, pack.Stderr = nil, nil
	if report, err := pack.CombinedOutput(); err != nil {
		b.errOut.Write(report)
		os.Remove(out)
		return fmt.Errorf("appimagetool: %w", err)
	}
	return nil
}

// fuseAppRun points LÖVE's launcher at the game, on the line it leaves for that.
func fuseAppRun(script []byte) ([]byte, error) {
	before := []byte("\n#FUSE_PATH=\"$APPDIR/my_game.love\"\n")
	if bytes.Count(script, before) != 1 {
		return nil, errors.New("LÖVE's AppRun has changed: no FUSE_PATH line to fill in")
	}
	return bytes.Replace(script, before, []byte("\nFUSE_PATH=\"$APPDIR/spppd.love\"\n"), 1), nil
}

// macos is an app for macOS 10.15 and later, unsigned: players open it with
// right-click, Open.
func (b *builder) macos() error {
	dir, out := b.path("dist", "macos"), b.artifact("-macos.zip")
	if err := freshDir(dir, out); err != nil {
		return err
	}
	src, err := b.fetchLove("love-macos")
	if err != nil {
		return err
	}
	if err := unzip(filepath.Join(src, "love-macos.zip"), dir); err != nil {
		return err
	}
	app := filepath.Join(dir, "SPPPD.app")
	if err := os.Rename(filepath.Join(dir, "love.app"), app); err != nil {
		return err
	}
	resources := filepath.Join(app, "Contents", "Resources")
	if err := copyFile(b.artifact(".love"), filepath.Join(resources, "spppd.love")); err != nil {
		return err
	}
	if err := copyFile(b.path("icons", "spppd.icns"), filepath.Join(resources, "spppd.icns")); err != nil {
		return err
	}
	if err := b.run("python3", b.path("bin", "mac-plist"), filepath.Join(app, "Contents", "Info.plist"), b.version); err != nil {
		return err
	}
	if err := copyFile(b.path("LICENSE"), filepath.Join(dir, "LICENSE.txt")); err != nil {
		return err
	}
	return writeZip(out, source{dir, []string{"SPPPD.app", "LICENSE.txt"}})
}

func (b *builder) copyFontLicences(dir string) error {
	for _, name := range []string{"OFL.txt", "OFL-Barlow.txt"} {
		if err := copyFile(b.path("assets", "fonts", name), filepath.Join(dir, name)); err != nil {
			return err
		}
	}
	return nil
}
