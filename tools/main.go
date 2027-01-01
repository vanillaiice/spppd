// Command spppd runs the project's own chores: for now, packing the game for each
// desktop. Run it through bin/spppd, which builds it first. The Makefile's targets
// call it too. Standard library only, so it builds anywhere Go does.
package main

import (
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
)

const usage = `usage: spppd <command>

  build [-reuse-love] <target>...   pack the game into dist/
  version                           print the game's version (src/config.lua)

Run spppd build -h for the targets.
`

// errUsage means the help has been printed already.
var errUsage = errors.New("usage")

func main() {
	err := run(os.Args[1:], os.Stdout, os.Stderr)
	switch {
	case err == nil:
	case errors.Is(err, errUsage):
		os.Exit(2)
	default:
		fmt.Fprintln(os.Stderr, "spppd:", err)
		os.Exit(1)
	}
}

func run(args []string, stdout, stderr io.Writer) error {
	if len(args) == 0 {
		fmt.Fprint(stderr, usage)
		return errUsage
	}
	switch args[0] {
	case "help", "-h", "-help", "--help":
		fmt.Fprint(stdout, usage)
		return nil
	case "build":
		return buildCommand(args[1:], stdout, stderr)
	case "version":
		if len(args) > 1 {
			return fmt.Errorf("version takes no arguments, got %q", args[1:])
		}
		root, err := findRoot()
		if err != nil {
			return err
		}
		version, err := readVersion(root)
		if err != nil {
			return err
		}
		fmt.Fprintln(stdout, version)
		return nil
	}
	fmt.Fprint(stderr, usage)
	return fmt.Errorf("unknown command %q", args[0])
}

// findRoot is the repository this program was built in (bin/spppd puts it in
// tools/), so it works from any folder.
func findRoot() (string, error) {
	exe, err := os.Executable()
	if err != nil {
		return "", err
	}
	root := filepath.Dir(filepath.Dir(exe))
	if _, err := os.Stat(filepath.Join(root, "src", "config.lua")); err != nil {
		return "", fmt.Errorf("%s isn't the SPPPD repository: run bin/spppd", root)
	}
	return root, nil
}
