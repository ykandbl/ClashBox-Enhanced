//go:build !ohos || !cgo

package platform

import "errors"

var ErrNativeNetBindUnavailable = errors.New("native physical net bind unavailable")

func InvalidatePhysicalNetCache() {}

func BindSocketToPhysicalNet(fd int) error {
	return ErrNativeNetBindUnavailable
}
