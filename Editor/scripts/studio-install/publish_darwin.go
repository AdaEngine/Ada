package main

import "golang.org/x/sys/unix"

func publish(source, dest string) error {
	return unix.RenamexNp(source, dest, unix.RENAME_EXCL)
}
