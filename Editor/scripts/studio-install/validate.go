package main

import (
	"context"
	"debug/elf"
	"debug/macho"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"time"
)

var errArchitecture = errors.New("release does not support this CPU")

func verify(ctx context.Context, root string) error {
	if runtime.GOOS == "linux" {
		if err := layout(root, "", []string{"AdaEditor", "adastudio", "ada-studio", "gravity-lsp", "AdaPackageTool"}, []string{"AdaEditor_AdaEditor.resources/Assets", "AdaEngine_AdaRender.resources"}); err != nil {
			return err
		}
		want := map[string]elf.Machine{"amd64": elf.EM_X86_64, "arm64": elf.EM_AARCH64}[runtime.GOARCH]
		for _, file := range []string{"AdaEditor", "gravity-lsp", "AdaPackageTool", "BuildSDK/AdaScript/gravity", "lib/liblore.so", "lib/libswiftCore.so"} {
			exe, err := elf.Open(filepath.Join(root, file))
			if err != nil {
				return fmt.Errorf("%s: %w", file, err)
			}
			exe.Close()
			if exe.Machine != want || exe.Class != elf.ELFCLASS64 {
				return fmt.Errorf("%s: %w", file, errArchitecture)
			}
		}
		return nil
	}
	if err := macLayout(root, runtime.GOARCH); err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(ctx, 2*time.Minute)
	defer cancel()
	// Require Ada's Developer ID team and the notarized standalone distribution.
	requirement := `anchor apple generic and identifier "org.adaengine.editor" and certificate leaf[subject.OU] = "8PYCRS3EA3" and notarized`
	if err := exec.CommandContext(ctx, "/usr/bin/codesign", "--verify", "--strict", "--deep", root).Run(); err != nil {
		return fmt.Errorf("invalid application or nested code signature: %w", err)
	}
	if err := exec.CommandContext(ctx, "/usr/bin/codesign", "--verify", "-R", "="+requirement, root).Run(); err != nil {
		return fmt.Errorf("Ada Studio signature or notarization check failed: %w", err)
	}
	if err := exec.CommandContext(ctx, "/usr/sbin/spctl", "--assess", "--type", "execute", root).Run(); err != nil {
		return fmt.Errorf("macOS rejected this application: %w", err)
	}
	plist := filepath.Join(root, "Contents/Info.plist")
	for key, want := range map[string]string{"AdaEditorDistribution": "standalone", "CFBundleExecutable": "Ada Studio", "CFBundleIdentifier": "org.adaengine.editor"} {
		b, err := exec.CommandContext(ctx, "/usr/bin/plutil", "-extract", key, "raw", "-o", "-", plist).Output()
		if err != nil || strings.TrimSpace(string(b)) != want {
			return fmt.Errorf("unexpected application metadata: %s", key)
		}
	}
	return nil
}

func layout(root, resources string, executables, dirs []string) error {
	for _, file := range append(executables, filepath.Join(resources, "BuildSDK/AdaScript/gravity")) {
		s, err := os.Stat(filepath.Join(root, file))
		if err != nil || !s.Mode().IsRegular() || s.Mode()&0111 == 0 {
			return fmt.Errorf("missing executable %s", file)
		}
	}
	for _, dir := range dirs {
		s, err := os.Stat(filepath.Join(root, resources, dir))
		if err != nil || !s.IsDir() {
			return fmt.Errorf("missing resources %s", dir)
		}
	}
	sdk := filepath.Join(root, resources, "BuildSDK")
	for _, file := range []string{"AdaEngine/Package.swift", "AdaScript/Package.swift", "AdaScript/tools/aot_build.py"} {
		if s, err := os.Stat(filepath.Join(sdk, file)); err != nil || !s.Mode().IsRegular() {
			return fmt.Errorf("missing BuildSDK/%s", file)
		}
	}
	manifest := filepath.Join(sdk, "sdk.json")
	if s, err := os.Stat(manifest); err != nil || !s.Mode().IsRegular() || s.Size() > 1<<20 {
		return errors.New("missing or oversized BuildSDK manifest")
	}
	b, err := os.ReadFile(manifest)
	var info struct {
		SchemaVersion    int
		Engine, Compiler string
	}
	if err != nil || json.Unmarshal(b, &info) != nil || info.SchemaVersion != 1 || info.Engine != "AdaEngine" || info.Compiler != "AdaScript" {
		return errors.New("invalid BuildSDK manifest")
	}
	return nil
}

func macLayout(root, cpu string) error {
	files := []string{"Contents/MacOS/Ada Studio", "Contents/MacOS/adastudio"}
	if err := layout(root, "Contents/Resources", files, []string{"AdaEditor_AdaEditor.bundle", "AdaEngine_AdaRender.bundle"}); err != nil {
		return err
	}
	for _, file := range append(files, "Contents/Resources/BuildSDK/AdaScript/gravity") {
		if err := checkMach(filepath.Join(root, file), cpu); err != nil {
			return fmt.Errorf("%s: %w", file, err)
		}
	}
	return nil
}

func checkMach(file, cpu string) error {
	want := map[string]macho.Cpu{"amd64": macho.CpuAmd64, "arm64": macho.CpuArm64}[cpu]
	fat, err := macho.OpenFat(file)
	if err == nil {
		defer fat.Close()
		for _, arch := range fat.Arches {
			if arch.Cpu == want {
				return nil
			}
		}
		return errArchitecture
	}
	if !errors.Is(err, macho.ErrNotFat) {
		return err
	}
	single, err := macho.Open(file)
	if err != nil {
		return err
	}
	defer single.Close()
	if single.Cpu != want {
		return errArchitecture
	}
	return nil
}
