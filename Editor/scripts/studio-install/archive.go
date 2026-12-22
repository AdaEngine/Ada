package main

import (
	"archive/tar"
	"archive/zip"
	"compress/gzip"
	"context"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path"
	"strings"
)

const maxEntries = 100000
const maxExpanded = 8 << 30

type extraction struct {
	ctx       context.Context
	root      *os.Root
	top       string
	seen      map[string]bool
	dirs      map[string]bool
	links     map[string]string
	remaining int64
}

func unpack(ctx context.Context, file, name, dest string) error {
	if err := os.Mkdir(dest, 0755); err != nil {
		return err
	}
	root, err := os.OpenRoot(dest)
	if err != nil {
		return err
	}
	defer root.Close()
	e := extraction{
		ctx: ctx, root: root, top: strings.TrimSuffix(name, ".tar.gz"),
		seen: map[string]bool{}, dirs: map[string]bool{".": true}, links: map[string]string{}, remaining: maxExpanded,
	}
	if strings.HasSuffix(name, ".zip") {
		e.top = "Ada Studio.app"
		err = e.readZip(file)
	} else {
		err = e.readTar(file)
	}
	if err != nil {
		return err
	}
	// Never write a file through a link. Resolve chains beneath the staging root only.
	for p, target := range e.links {
		if err := root.Symlink(target, p); err != nil {
			return err
		}
	}
	for p := range e.links {
		if _, err := root.Stat(p); err != nil {
			return fmt.Errorf("invalid archive link %q: %w", p, err)
		}
	}
	return ctx.Err()
}

type limitedInput struct {
	ctx    context.Context
	source io.Reader
}

func (r limitedInput) Read(b []byte) (int, error) {
	if err := r.ctx.Err(); err != nil {
		return 0, err
	}
	return r.source.Read(b)
}

// Reject aliases (including case and Unicode normalization collisions on macOS).
// Implicit parents are allowed only with exactly the same spelling.
func (e *extraction) directory(dir string) error {
	if e.dirs[dir] {
		return nil
	}
	if err := e.directory(path.Dir(dir)); err != nil {
		return err
	}
	if len(e.dirs) >= maxEntries {
		return errors.New("too many archive directories")
	}
	if err := e.root.Mkdir(dir, 0755); err != nil {
		return err
	}
	e.dirs[dir] = true
	return nil
}

func (e *extraction) entry(name string, mode fs.FileMode, size int64, data io.Reader) error {
	if err := e.ctx.Err(); err != nil {
		return err
	}
	if mode.IsDir() {
		name = strings.TrimSuffix(name, "/")
	}
	if !fs.ValidPath(name) || name == "." || strings.ContainsAny(name, "\\\x00") || len(name) > 4096 || strings.Count(name, "/") > 128 {
		return fmt.Errorf("unsafe archive path %q", name)
	}
	if e.seen[name] || len(e.seen) >= maxEntries || size < 0 || size > e.remaining {
		return fmt.Errorf("duplicate entry or size limit exceeded at %q", name)
	}
	e.seen[name] = true
	e.remaining -= size
	top, relative, child := strings.Cut(name, "/")
	if top != e.top || !child {
		if top == e.top && mode.IsDir() {
			return nil
		}
		return fmt.Errorf("unexpected archive root %q", name)
	}
	if err := e.directory(path.Dir(relative)); err != nil {
		return err
	}
	switch {
	case mode.IsDir():
		return e.directory(relative)
	case mode.Type() == os.ModeSymlink:
		if size > 4096 {
			return errors.New("archive link too long")
		}
		target, err := io.ReadAll(io.LimitReader(data, 4097))
		if err != nil {
			return err
		}
		if len(target) == 0 || len(target) > 4096 || path.IsAbs(string(target)) || strings.ContainsAny(string(target), "\\\x00") {
			return fmt.Errorf("unsafe archive link %q", relative)
		}
		e.links[relative] = string(target)
		return nil
	case mode.IsRegular():
		perm := fs.FileMode(0644)
		if mode.Perm()&0111 != 0 {
			perm = 0755
		}
		f, err := e.root.OpenFile(relative, os.O_CREATE|os.O_WRONLY|os.O_EXCL, perm)
		if err != nil {
			return err
		}
		n, err := io.Copy(f, io.LimitReader(limitedInput{e.ctx, data}, size+1))
		closeErr := f.Close()
		if err != nil {
			return err
		}
		if n != size {
			return fmt.Errorf("unexpected length for %q", relative)
		}
		return closeErr
	default:
		return fmt.Errorf("unsupported archive entry %q", relative)
	}
}

func (e *extraction) readZip(file string) error {
	z, err := zip.OpenReader(file)
	if err != nil {
		return err
	}
	defer z.Close()
	if len(z.File) > maxEntries {
		return errors.New("too many ZIP entries")
	}
	for _, f := range z.File {
		// ditto may include AppleDouble metadata outside the signed application.
		if strings.HasPrefix(f.Name, "__MACOSX/") || strings.HasPrefix(path.Base(f.Name), "._") {
			continue
		}
		r, err := f.Open()
		if err != nil {
			return err
		}
		err = e.entry(f.Name, f.Mode(), int64(f.UncompressedSize64), r)
		r.Close()
		if err != nil {
			return err
		}
	}
	return nil
}

func (e *extraction) readTar(file string) error {
	f, err := os.Open(file)
	if err != nil {
		return err
	}
	defer f.Close()
	gz, err := gzip.NewReader(f)
	if err != nil {
		return err
	}
	defer gz.Close()
	// Include tar headers, extension records and padding in the stream limit.
	stream := &io.LimitedReader{R: limitedInput{e.ctx, gz}, N: maxExpanded + (128 << 20)}
	reader := tar.NewReader(stream)
	for {
		h, err := reader.Next()
		if err == io.EOF {
			if _, err := io.Copy(io.Discard, stream); err != nil {
				return err
			}
			if stream.N == 0 {
				return errors.New("tar exceeds size limit")
			}
			return nil
		}
		if err != nil {
			return err
		}
		var data io.Reader = reader
		size := h.Size
		switch h.Typeflag {
		case tar.TypeReg, tar.TypeDir:
		case tar.TypeSymlink:
			data = strings.NewReader(h.Linkname)
			size = int64(len(h.Linkname))
		default:
			return fmt.Errorf("unsupported tar entry %q", h.Name)
		}
		if err := e.entry(h.Name, h.FileInfo().Mode(), size, data); err != nil {
			return err
		}
	}
}
