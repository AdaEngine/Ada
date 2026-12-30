package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestVerifyMacRelease(t *testing.T) {
	archive := os.Getenv("ADA_STUDIO_TEST_MACOS_ARCHIVE")
	if archive == "" {
		t.Skip("set ADA_STUDIO_TEST_MACOS_ARCHIVE to a notarized ZIP for this Mac")
	}
	app := filepath.Join(t.TempDir(), "Ada Studio.app")
	if err := unpack(t.Context(), archive, filepath.Base(archive), app); err != nil {
		t.Fatal(err)
	}
	if err := verify(t.Context(), app); err != nil {
		t.Fatalf("notarized Studio release rejected: %v", err)
	}
}
