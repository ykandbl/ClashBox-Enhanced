package main

import (
	"runtime"
	"runtime/debug"
	"sync"
	"time"

	"github.com/metacubex/mihomo/log"
)

const (
	coreGCPercent          = 40
	coreSoftMemoryLimit    = 96 << 20 // 96 MiB soft cap to curb VPN SwapFull kills
	memoryTrimCooldown     = 10 * time.Second
	postOpMemoryTrimDelay  = 2 * time.Second
)

var (
	memoryTrimMu    sync.Mutex
	lastMemoryTrim  time.Time
	memoryTrimTimer *time.Timer
	memoryTrimBusy  bool
)

func init() {
	debug.SetGCPercent(coreGCPercent)
	debug.SetMemoryLimit(coreSoftMemoryLimit)
}

// TrimCoreMemory runs a throttled GC + FreeOSMemory to return unused heap
// pages to the OS when the VPN extension receives a low-memory pressure signal
// or finishes a heavy config/tunnel transition.
func TrimCoreMemory(reason string, force bool) bool {
	memoryTrimMu.Lock()
	if memoryTrimBusy {
		memoryTrimMu.Unlock()
		return false
	}
	if !force && !lastMemoryTrim.IsZero() && time.Since(lastMemoryTrim) < memoryTrimCooldown {
		memoryTrimMu.Unlock()
		return false
	}
	memoryTrimBusy = true
	memoryTrimMu.Unlock()

	go func() {
		defer func() {
			memoryTrimMu.Lock()
			lastMemoryTrim = time.Now()
			memoryTrimBusy = false
			memoryTrimMu.Unlock()
		}()
		log.Infoln("[MemoryControl] trimming core heap reason=%s", reason)
		runtime.GC()
		debug.FreeOSMemory()
	}()
	return true
}

// SchedulePostOpMemoryTrim coalesces delayed memory release after config
// reloads and tunnel transitions without adding latency to the hot path.
func SchedulePostOpMemoryTrim(reason string) {
	memoryTrimMu.Lock()
	defer memoryTrimMu.Unlock()
	if memoryTrimTimer != nil {
		memoryTrimTimer.Stop()
	}
	memoryTrimTimer = time.AfterFunc(postOpMemoryTrimDelay, func() {
		TrimCoreMemory(reason, false)
	})
}
