package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"net/http"
	"os"
	"path/filepath"
	"time"
)

func removeAll(paths ...string) error {
	for _, path := range paths {
		if err := os.RemoveAll(path); err != nil {
			return err
		}
	}
	return nil
}

// freshDir empties dir, and removes what an earlier build left at the other paths.
func freshDir(dir string, others ...string) error {
	if err := removeAll(append(others, dir)...); err != nil {
		return err
	}
	return os.MkdirAll(dir, 0o755)
}

// joinFiles writes the sources one after the other, with the first one's mode.
func joinFiles(to string, from ...string) (err error) {
	info, err := os.Stat(from[0])
	if err != nil {
		return err
	}
	out, err := os.OpenFile(to, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, info.Mode().Perm())
	if err != nil {
		return err
	}
	defer func() { err = errors.Join(err, out.Close()) }()
	for _, path := range from {
		in, err := os.Open(path)
		if err != nil {
			return err
		}
		_, err = io.Copy(out, in)
		in.Close()
		if err != nil {
			return err
		}
	}
	return nil
}

func copyFile(from, to string) error {
	return joinFiles(to, from)
}

// copyTree copies a folder with its modes, and its links as links.
func copyTree(from, to string) error {
	return filepath.WalkDir(from, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		rel, err := filepath.Rel(from, path)
		if err != nil {
			return err
		}
		dest := filepath.Join(to, rel)
		switch {
		case entry.IsDir():
			return os.MkdirAll(dest, 0o755)
		case entry.Type()&fs.ModeSymlink != 0:
			link, err := os.Readlink(path)
			if err != nil {
				return err
			}
			return os.Symlink(link, dest)
		case entry.Type().IsRegular():
			return copyFile(path, dest)
		}
		return fmt.Errorf("can't copy %s: %s", path, entry.Type())
	})
}

func editFile(path string, edit func([]byte) ([]byte, error)) error {
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	if data, err = edit(data); err != nil {
		return err
	}
	return os.WriteFile(path, data, 0o644) // an existing file keeps its mode
}

// download is a file fetched once and checked every time it's used.
type download struct {
	file, url, sha256 string
}

func (d download) fetch(ctx context.Context, dir string, say io.Writer) (string, error) {
	path := filepath.Join(dir, d.file)
	sum, err := hashFile(path)
	if err == nil {
		if sum != d.sha256 {
			return "", fmt.Errorf("%s isn't the pinned file (sha256 %s): delete it to fetch it again", path, sum)
		}
		return path, nil
	}
	if !errors.Is(err, fs.ErrNotExist) {
		return "", err
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	fmt.Fprintln(say, "fetching", d.url)
	part := path + ".part"
	defer os.Remove(part)
	if err := get(ctx, d.url, part); err != nil {
		return "", err
	}
	if sum, err = hashFile(part); err != nil {
		return "", err
	}
	if sum != d.sha256 {
		return "", fmt.Errorf("%s has sha256 %s, not the pinned %s", d.url, sum, d.sha256)
	}
	return path, os.Rename(part, path)
}

func get(ctx context.Context, url, to string) (err error) {
	ctx, cancel := context.WithTimeout(ctx, 5*time.Minute)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return err
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("%s: %s", url, resp.Status)
	}
	out, err := os.OpenFile(to, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, 0o755)
	if err != nil {
		return err
	}
	defer func() { err = errors.Join(err, out.Close()) }()
	_, err = io.Copy(out, resp.Body)
	return err
}

func hashFile(path string) (string, error) {
	file, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer file.Close()
	hash := sha256.New()
	if _, err := io.Copy(hash, file); err != nil {
		return "", err
	}
	return hex.EncodeToString(hash.Sum(nil)), nil
}
