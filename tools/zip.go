package main

import (
	"archive/zip"
	"bytes"
	"compress/flate"
	"errors"
	"fmt"
	"hash/crc32"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"sync"
	"time"
)

// source is what to pack from one folder: the names in it, or everything when nil.
type source struct {
	dir   string
	names []string
}

type zipEntry struct {
	path   string
	header zip.FileHeader
	data   []byte
	err    error
}

// writeZip packs the sources, keeping modes, times and links. Files are compressed
// on every core, then written in order of name with their sizes up front, as zip
// does, so the simplest reader can take them. An archive cut short never gets the
// final name.
func writeZip(out string, sources ...source) error {
	var entries []*zipEntry
	for _, src := range sources {
		found, err := listEntries(src)
		if err != nil {
			return err
		}
		entries = append(entries, found...)
	}
	slices.SortFunc(entries, func(a, b *zipEntry) int { return strings.Compare(a.header.Name, b.header.Name) })
	for i := 1; i < len(entries); i++ {
		if entries[i].header.Name == entries[i-1].header.Name {
			return fmt.Errorf("two files for %s: %s and %s", entries[i].header.Name, entries[i-1].path, entries[i].path)
		}
	}

	var wg sync.WaitGroup
	slots := make(chan struct{}, runtime.GOMAXPROCS(0))
	for _, entry := range entries {
		wg.Go(func() {
			slots <- struct{}{}
			defer func() { <-slots }()
			entry.err = entry.compress()
		})
	}
	wg.Wait()

	part := out + ".part"
	defer os.Remove(part)
	if err := writeEntries(part, entries); err != nil {
		return err
	}
	return os.Rename(part, out)
}

func writeEntries(path string, entries []*zipEntry) (err error) {
	file, err := os.Create(path)
	if err != nil {
		return err
	}
	defer func() { err = errors.Join(err, file.Close()) }()
	archive := zip.NewWriter(file)
	for _, entry := range entries {
		if entry.err != nil {
			return entry.err
		}
		w, err := archive.CreateRaw(&entry.header)
		if err != nil {
			return err
		}
		if _, err := w.Write(entry.data); err != nil {
			return err
		}
	}
	return archive.Close()
}

func listEntries(src source) ([]*zipEntry, error) {
	names := src.names
	if names == nil {
		found, err := os.ReadDir(src.dir)
		if err != nil {
			return nil, err
		}
		for _, entry := range found {
			names = append(names, entry.Name())
		}
	}
	var entries []*zipEntry
	for _, name := range names {
		err := filepath.WalkDir(filepath.Join(src.dir, name), func(path string, found fs.DirEntry, err error) error {
			if err != nil {
				return err
			}
			info, err := found.Info()
			if err != nil {
				return err
			}
			if !info.IsDir() && !info.Mode().IsRegular() && info.Mode()&fs.ModeSymlink == 0 {
				return fmt.Errorf("can't pack %s: %s", path, info.Mode())
			}
			rel, err := filepath.Rel(src.dir, path)
			if err != nil {
				return err
			}
			entry := &zipEntry{path: path}
			entry.header.Name = filepath.ToSlash(rel)
			if info.IsDir() {
				entry.header.Name += "/"
			}
			entry.header.SetMode(info.Mode())
			entry.header.ReaderVersion = 20
			entry.header.Flags = 0x800 // the name is UTF-8
			//lint:ignore SA1019 CreateRaw writes these two and not Modified
			entry.header.ModifiedDate, entry.header.ModifiedTime = dosTime(info.ModTime())
			entries = append(entries, entry)
			return nil
		})
		if err != nil {
			return nil, err
		}
	}
	return entries, nil
}

// dosTime is a zip's own date and time, which are local.
func dosTime(t time.Time) (date, clock uint16) {
	t = t.Local()
	if t.Year() < 1980 {
		return 1<<5 | 1, 0
	}
	return uint16((t.Year()-1980)<<9 | int(t.Month())<<5 | t.Day()),
		uint16(t.Hour()<<11 | t.Minute()<<5 | t.Second()/2)
}

func (e *zipEntry) compress() error {
	mode := e.header.Mode()
	if mode.IsDir() {
		return nil
	}
	var raw []byte
	var err error
	if mode&fs.ModeSymlink != 0 {
		var link string
		link, err = os.Readlink(e.path)
		raw = []byte(link)
	} else {
		raw, err = os.ReadFile(e.path)
	}
	if err != nil {
		return err
	}
	e.header.CRC32 = crc32.ChecksumIEEE(raw)
	e.header.UncompressedSize64 = uint64(len(raw))
	e.data = raw
	var packed bytes.Buffer
	w, err := flate.NewWriter(&packed, flate.BestCompression)
	if err != nil {
		return err
	}
	if _, err := w.Write(raw); err != nil {
		return err
	}
	if err := w.Close(); err != nil {
		return err
	}
	// Music and pictures are compressed already, and stay as they are.
	if packed.Len() < len(raw) {
		e.header.Method = zip.Deflate
		e.data = packed.Bytes()
	}
	e.header.CompressedSize64 = uint64(len(e.data))
	return nil
}

// unzip unpacks an archive into dir, keeping modes and links.
func unzip(path, dir string) error {
	archive, err := zip.OpenReader(path)
	if err != nil {
		return fmt.Errorf("%s: %w", path, err)
	}
	defer archive.Close()
	// Links last, so no file is ever written through one.
	var links []*zip.File
	for _, file := range archive.File {
		if !filepath.IsLocal(file.Name) {
			return fmt.Errorf("%s: %q would land outside the folder", path, file.Name)
		}
		dest := filepath.Join(dir, file.Name)
		if file.Mode().IsDir() {
			if err := os.MkdirAll(dest, 0o755); err != nil {
				return err
			}
			continue
		}
		if err := os.MkdirAll(filepath.Dir(dest), 0o755); err != nil {
			return err
		}
		if file.Mode()&fs.ModeSymlink != 0 {
			links = append(links, file)
			continue
		}
		if err := unzipFile(file, dest); err != nil {
			return fmt.Errorf("%s: %w", file.Name, err)
		}
	}
	for _, file := range links {
		in, err := file.Open()
		if err != nil {
			return err
		}
		link, err := io.ReadAll(in)
		in.Close()
		if err != nil {
			return err
		}
		if err := os.Symlink(string(link), filepath.Join(dir, file.Name)); err != nil {
			return err
		}
	}
	return nil
}

func unzipFile(file *zip.File, dest string) (err error) {
	in, err := file.Open()
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := os.OpenFile(dest, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, file.Mode().Perm())
	if err != nil {
		return err
	}
	_, err = io.Copy(out, in)
	if err = errors.Join(err, out.Close()); err != nil {
		return err
	}
	return os.Chtimes(dest, file.Modified, file.Modified)
}
