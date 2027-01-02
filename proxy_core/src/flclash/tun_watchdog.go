//go:build ohos && cgo

package main

import (
	"context"
	"time"

	"github.com/metacubex/mihomo/log"
	"github.com/metacubex/mihomo/tunnel/statistic"
	"golang.org/x/sys/unix"
)

const (
	tunStallWindow      = 8 * time.Second
	tunWatchPollMs      = 1000
	tunStallResultToken = "__TUN_STALLED__"
)

// startTunWatchdog observes a duplicated TUN file descriptor for kernel-level
// teardown (POLLHUP/POLLERR/POLLNVAL) or prolonged unread backlog where apps
// keep queuing packets into vpn-tun while userspace stops making progress.
// It never reads packets from the fd and consumes zero network traffic.
//
// The returned stop function wakes unix.Poll via a pipe and waits until the
// duplicated TUN fd is closed synchronously, preventing EBUSY (16) on
// immediate StopVpn -> StartVpn rebuilds.
func startTunWatchdog(ctx context.Context, tunFd int, onStall func(reason string)) func() {
	if tunFd <= 0 || onStall == nil {
		return func() {}
	}
	dupFd, err := unix.FcntlInt(uintptr(tunFd), unix.F_DUPFD_CLOEXEC, 0)
	if err != nil {
		log.Warnln("[TunWatchdog] failed to dup tun fd=%d: %v", tunFd, err)
		return func() {}
	}

	var wakePipe [2]int
	hasWakePipe := unix.Pipe2(wakePipe[:], unix.O_CLOEXEC|unix.O_NONBLOCK) == nil
	done := make(chan struct{})

	go func() {
		defer close(done)
		defer unix.Close(dupFd)
		if hasWakePipe {
			defer unix.Close(wakePipe[0])
		}
		var stallSince time.Time
		var stallBaseBytes int64
		fds := []unix.PollFd{{Fd: int32(dupFd), Events: unix.POLLIN}}
		if hasWakePipe {
			fds = append(fds, unix.PollFd{Fd: int32(wakePipe[0]), Events: unix.POLLIN})
		}

		for ctx.Err() == nil {
			fds[0].Revents = 0
			if hasWakePipe {
				fds[1].Revents = 0
			}
			n, pollErr := unix.Poll(fds, tunWatchPollMs)
			if ctx.Err() != nil {
				return
			}
			if hasWakePipe && fds[1].Revents != 0 {
				return
			}
			if pollErr != nil {
				if pollErr == unix.EINTR {
					continue
				}
				log.Warnln("[TunWatchdog] poll error on fd=%d: %v", tunFd, pollErr)
				return
			}
			if n <= 0 {
				stallSince = time.Time{}
				continue
			}

			revents := fds[0].Revents
			if revents&(unix.POLLERR|unix.POLLHUP|unix.POLLNVAL) != 0 {
				log.Warnln("[TunWatchdog] tun fd closed/errored revents=0x%x", revents)
				onStall("fd_closed")
				return
			}

			if revents&unix.POLLIN != 0 {
				up, down := statistic.DefaultManager.Total()
				total := up + down
				if stallSince.IsZero() {
					stallSince = time.Now()
					stallBaseBytes = total
				} else if total != stallBaseBytes {
					// Userspace is actively forwarding packets; reset timer.
					stallSince = time.Now()
					stallBaseBytes = total
				} else if time.Since(stallSince) >= tunStallWindow {
					log.Warnln("[TunWatchdog] tun read stall detected for %s (bytes=%d)", tunStallWindow, total)
					onStall("read_stall")
					return
				}
				// Back off briefly when POLLIN is hot so we don't busy-spin.
				select {
				case <-ctx.Done():
					return
				case <-time.After(500 * time.Millisecond):
				}
			} else {
				stallSince = time.Time{}
			}
		}
	}()

	stopped := false
	return func() {
		if stopped {
			return
		}
		stopped = true
		if hasWakePipe {
			_ = unix.Close(wakePipe[1])
		}
		select {
		case <-done:
		case <-time.After(300 * time.Millisecond):
		}
	}
}
