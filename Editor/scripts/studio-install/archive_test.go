package main

import (
	"archive/zip"
	"context"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

type member struct {
	name    string
	content string
	mode    os.FileMode
}

func makeZIP(t *testing.T, entries ...member) string {
	t.Helper()
	f, err := os.CreateTemp(t.TempDir(), "archive-*.zip")
	if err != nil {
		t.Fatal(err)
	}
	z := zip.NewWriter(f)
	for _, m := range entries {
		h := zip.FileHeader{Name: "Ada Studio.app/" + m.name}
		h.SetMode(m.mode)
		w, err := z.CreateHeader(&h)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := w.Write([]byte(m.content)); err != nil {
			t.Fatal(err)
		}
	}
	if err := z.Close(); err != nil {
		t.Fatal(err)
	}
	if err := f.Close(); err != nil {
		t.Fatal(err)
	}
	return f.Name()
}

func TestArchivePaths(t *testing.T) {
	for name, entries := range map[string][]member{
		"escape":        {{"../outside", "x", 0644}},
		"duplicate":     {{"file", "first", 0644}, {"file", "again", 0644}},
		"collision":     {{"dir", "x", 0644}, {"dir/file", "child", 0644}},
		"device":        {{"pipe", "", os.ModeNamedPipe}},
		"absolute link": {{"link", "/etc/passwd", os.ModeSymlink}},
		"broken link":   {{"link", "absent", os.ModeSymlink}},
		"link chain":    {{"escape", "../outside", os.ModeSymlink}, {"second", "escape", os.ModeSymlink}},
		"link parent":   {{"link", "..", os.ModeSymlink}, {"link/outside", "x", 0644}},
	} {
		t.Run(name, func(t *testing.T) {
			dest := t.TempDir()
			if err := unpack(t.Context(), makeZIP(t, entries...), "archive.zip", filepath.Join(dest, "test.app")); err == nil {
				t.Fatal("accepted unsafe entry")
			}
			if _, err := os.Lstat(filepath.Join(dest, "outside")); !os.IsNotExist(err) {
				t.Fatal("wrote outside root")
			}
		})
	}
}

func TestFrameworkLinks(t *testing.T) {
	z := makeZIP(t, member{"Current", "Versions/Current/bin", os.ModeSymlink}, member{"Versions/Current", "B", os.ModeSymlink}, member{"Versions/B/bin", "binary", 0755})
	root := filepath.Join(t.TempDir(), "test.app")
	if err := unpack(t.Context(), z, "test.zip", root); err != nil {
		t.Fatal(err)
	}
	if s, err := os.Stat(filepath.Join(root, "Current")); err != nil || s.Mode()&0111 == 0 {
		t.Fatal("lost executable link", err)
	}
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	if err := unpack(ctx, z, "test.zip", filepath.Join(t.TempDir(), "new")); !errors.Is(err, context.Canceled) {
		t.Fatal(err)
	}
}

func TestEntryLimits(t *testing.T) {
	for _, entry := range []member{
		{strings.Repeat("a/", 130) + "file", "", 0644},
		{"link", strings.Repeat("a", 4097), os.ModeSymlink},
		{"large", "exceeds budget", 0644},
	} {
		e := extraction{ctx: t.Context(), top: "Studio", seen: map[string]bool{}, remaining: 5}
		if err := e.entry("Studio/"+entry.name, entry.mode, int64(len(entry.content)), strings.NewReader(entry.content)); err == nil {
			t.Fatal("accepted oversized entry")
		}
	}
}

// Run against verified release archives when present, including on non-Apple builders.
func TestMacDistributions(t *testing.T) {
	dir := os.Getenv("ADA_STUDIO_TEST_RELEASES")
	if dir == "" {
		t.Skip("set ADA_STUDIO_TEST_RELEASES to a folder containing the two official ZIPs")
	}
	for name, universalEditor := range map[string]bool{
		"Ada-Studio-1.1.0-20261213-macOS-arm64-notarized.zip": false,
		"AdaEngine-1.0.0-20261013-macOS.zip":                  true,
	} {
		t.Run(name, func(t *testing.T) {
			dest := filepath.Join(t.TempDir(), "Ada Studio.app")
			if err := unpack(t.Context(), filepath.Join(dir, name), name, dest); err != nil {
				t.Fatal(err)
			}
			if err := macLayout(dest, "arm64"); err != nil {
				t.Fatal(err)
			}
			for _, binary := range []string{"Ada Studio", "adastudio"} {
				err := checkMach(filepath.Join(dest, "Contents/MacOS", binary), "amd64")
				if (universalEditor && err != nil) || (!universalEditor && !errors.Is(err, errArchitecture)) {
					t.Fatal("unexpected Intel slice", binary, err)
				}
			}
			// Even the legacy universal editor ships an arm64-only AdaScript compiler.
			if err := macLayout(dest, "amd64"); !errors.Is(err, errArchitecture) {
				t.Fatal("accepted an incompatible SDK compiler on Intel", err)
			}
		})
	}
}
