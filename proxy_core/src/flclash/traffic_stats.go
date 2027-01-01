package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/log"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

const (
	trafficStatsFileName     = "traffic_stats.json"
	trafficStatsMaxDays      = 30
	trafficStatsMaxDomains   = 200
	trafficStatsMaxOutbounds = 80
)

type TrafficCounters struct {
	Up   int64 `json:"up"`
	Down int64 `json:"down"`
	Hits int64 `json:"hits,omitempty"`
}

type DayTrafficBucket struct {
	Date      string                      `json:"date"` // YYYY-MM-DD
	Hours     map[string]*TrafficCounters `json:"hours"`
	Outbounds map[string]*TrafficCounters `json:"outbounds"`
	Domains   map[string]*TrafficCounters `json:"domains"`
	TotalUp   int64                       `json:"totalUp"`
	TotalDown int64                       `json:"totalDown"`
}

type TrafficStatsStore struct {
	Version int                          `json:"version"`
	Days    map[string]*DayTrafficBucket `json:"days"`
}

type TrafficSeriesPoint struct {
	Label string `json:"label"`
	Up    int64  `json:"up"`
	Down  int64  `json:"down"`
}

type TrafficRankItem struct {
	Name string `json:"name"`
	Up   int64  `json:"up"`
	Down int64  `json:"down"`
	Hits int64  `json:"hits"`
}

type TrafficStatsReport struct {
	RangeDays    int                  `json:"rangeDays"`
	TotalUp      int64                `json:"totalUp"`
	TotalDown    int64                `json:"totalDown"`
	Series       []TrafficSeriesPoint `json:"series"`
	TopOutbounds []TrafficRankItem    `json:"topOutbounds"`
	TopDomains   []TrafficRankItem    `json:"topDomains"`
}

type connWatermark struct {
	up   int64
	down int64
}

var (
	trafficStatsMu      sync.Mutex
	trafficStatsLoaded  bool
	trafficStatsStarted bool
	trafficStatsDirty   bool
	trafficStatsData    = TrafficStatsStore{Version: 1, Days: map[string]*DayTrafficBucket{}}
	lastTotalUp         int64
	lastTotalDown       int64
	connWatermarks      = map[string]connWatermark{}
)

func trafficStatsPath() string {
	home := constant.Path.HomeDir()
	if home == "" {
		return ""
	}
	return filepath.Join(home, trafficStatsFileName)
}

func loadTrafficStatsLocked() {
	if trafficStatsLoaded {
		return
	}
	trafficStatsLoaded = true
	p := trafficStatsPath()
	if p == "" {
		return
	}
	data, err := os.ReadFile(p)
	if err != nil {
		return
	}
	var loaded TrafficStatsStore
	if err := json.Unmarshal(data, &loaded); err == nil && loaded.Days != nil {
		trafficStatsData = loaded
		pruneOldTrafficDaysLocked(time.Now())
	}
}

func saveTrafficStatsLocked() {
	if !trafficStatsDirty {
		return
	}
	p := trafficStatsPath()
	if p == "" {
		return
	}
	pruneOldTrafficDaysLocked(time.Now())
	data, err := json.Marshal(&trafficStatsData)
	if err != nil {
		return
	}
	tmp := p + ".tmp"
	if err := os.WriteFile(tmp, data, 0600); err != nil {
		log.Warnln("[TrafficStats] write error: %v", err)
		return
	}
	if err := os.Rename(tmp, p); err == nil {
		trafficStatsDirty = false
	}
}

func ensureDayBucketLocked(dateKey string) *DayTrafficBucket {
	if trafficStatsData.Days == nil {
		trafficStatsData.Days = map[string]*DayTrafficBucket{}
	}
	day, ok := trafficStatsData.Days[dateKey]
	if !ok || day == nil {
		day = &DayTrafficBucket{
			Date:      dateKey,
			Hours:     map[string]*TrafficCounters{},
			Outbounds: map[string]*TrafficCounters{},
			Domains:   map[string]*TrafficCounters{},
		}
		trafficStatsData.Days[dateKey] = day
	}
	if day.Hours == nil {
		day.Hours = map[string]*TrafficCounters{}
	}
	if day.Outbounds == nil {
		day.Outbounds = map[string]*TrafficCounters{}
	}
	if day.Domains == nil {
		day.Domains = map[string]*TrafficCounters{}
	}
	return day
}

func pruneTopMap(m map[string]*TrafficCounters, limit int) {
	if len(m) <= limit {
		return
	}
	type entry struct {
		key   string
		total int64
	}
	list := make([]entry, 0, len(m))
	for k, v := range m {
		if v == nil {
			continue
		}
		list = append(list, entry{key: k, total: v.Up + v.Down})
	}
	sort.Slice(list, func(i, j int) bool { return list[i].total > list[j].total })
	for i := limit; i < len(list); i++ {
		delete(m, list[i].key)
	}
}

func pruneOldTrafficDaysLocked(now time.Time) {
	cutoff := now.AddDate(0, 0, -(trafficStatsMaxDays - 1)).Format("2006-01-02")
	for k, day := range trafficStatsData.Days {
		if k < cutoff || day == nil {
			delete(trafficStatsData.Days, k)
			continue
		}
		pruneTopMap(day.Domains, trafficStatsMaxDomains)
		pruneTopMap(day.Outbounds, trafficStatsMaxOutbounds)
	}
}

func sampleTrafficOnce(now time.Time) {
	upTotal, downTotal := statistic.DefaultManager.Total()
	snap := statistic.DefaultManager.Snapshot()

	trafficStatsMu.Lock()
	defer trafficStatsMu.Unlock()
	loadTrafficStatsLocked()

	deltaUp := upTotal - lastTotalUp
	deltaDown := downTotal - lastTotalDown
	if deltaUp < 0 {
		deltaUp = upTotal
	}
	if deltaDown < 0 {
		deltaDown = downTotal
	}
	lastTotalUp = upTotal
	lastTotalDown = downTotal

	dateKey := now.Format("2006-01-02")
	hourKey := now.Format("15")
	day := ensureDayBucketLocked(dateKey)

	if deltaUp > 0 || deltaDown > 0 {
		day.TotalUp += deltaUp
		day.TotalDown += deltaDown
		hb, ok := day.Hours[hourKey]
		if !ok || hb == nil {
			hb = &TrafficCounters{}
			day.Hours[hourKey] = hb
		}
		hb.Up += deltaUp
		hb.Down += deltaDown
		trafficStatsDirty = true
	}

	aliveIds := make(map[string]struct{}, len(snap.Connections))
	for _, conn := range snap.Connections {
		if conn == nil {
			continue
		}
		id := conn.UUID.String()
		aliveIds[id] = struct{}{}
		curUp := conn.UploadTotal.Load()
		curDown := conn.DownloadTotal.Load()
		prev, existed := connWatermarks[id]
		dUp := curUp - prev.up
		dDown := curDown - prev.down
		if dUp < 0 {
			dUp = curUp
		}
		if dDown < 0 {
			dDown = curDown
		}
		connWatermarks[id] = connWatermark{up: curUp, down: curDown}

		if dUp == 0 && dDown == 0 && existed {
			continue
		}

		meta := conn.Metadata
		host := ""
		if meta != nil {
			if meta.Host != "" {
				host = strings.ToLower(strings.TrimSuffix(meta.Host, "."))
			} else if meta.SniffHost != "" {
				host = strings.ToLower(strings.TrimSuffix(meta.SniffHost, "."))
			} else if meta.DstIP.IsValid() {
				host = meta.DstIP.String()
			}
		}
		if host != "" {
			dc, ok := day.Domains[host]
			if !ok || dc == nil {
				dc = &TrafficCounters{}
				day.Domains[host] = dc
			}
			dc.Up += dUp
			dc.Down += dDown
			if !existed {
				dc.Hits++
			}
			trafficStatsDirty = true
		}

		chains := conn.Chain
		outbound := "DIRECT"
		if len(chains) > 0 && chains[0] != "" {
			outbound = chains[0]
		}
		oc, ok := day.Outbounds[outbound]
		if !ok || oc == nil {
			oc = &TrafficCounters{}
			day.Outbounds[outbound] = oc
		}
		oc.Up += dUp
		oc.Down += dDown
		if !existed {
			oc.Hits++
		}
		trafficStatsDirty = true
	}

	// Prune closed connections from watermark map
	for id := range connWatermarks {
		if _, ok := aliveIds[id]; !ok {
			delete(connWatermarks, id)
		}
	}
}

func startTrafficStatsCollector() {
	trafficStatsMu.Lock()
	if trafficStatsStarted {
		trafficStatsMu.Unlock()
		return
	}
	trafficStatsStarted = true
	loadTrafficStatsLocked()
	trafficStatsMu.Unlock()

	go func() {
		sampleTicker := time.NewTicker(15 * time.Second)
		flushTicker := time.NewTicker(60 * time.Second)
		defer sampleTicker.Stop()
		defer flushTicker.Stop()
		for {
			select {
			case now := <-sampleTicker.C:
				if runTime != nil {
					sampleTrafficOnce(now)
				}
			case <-flushTicker.C:
				trafficStatsMu.Lock()
				saveTrafficStatsLocked()
				trafficStatsMu.Unlock()
			}
		}
	}()
}

func flushTrafficStatsNow() {
	if runTime != nil {
		sampleTrafficOnce(time.Now())
	}
	trafficStatsMu.Lock()
	saveTrafficStatsLocked()
	trafficStatsMu.Unlock()
}

func buildTrafficStatsReport(store TrafficStatsStore, now time.Time, rangeDays int) TrafficStatsReport {
	if rangeDays != 1 && rangeDays != 7 && rangeDays != 30 {
		rangeDays = 1
	}
	report := TrafficStatsReport{
		RangeDays:    rangeDays,
		Series:       []TrafficSeriesPoint{},
		TopOutbounds: []TrafficRankItem{},
		TopDomains:   []TrafficRankItem{},
	}

	outboundAgg := map[string]*TrafficCounters{}
	domainAgg := map[string]*TrafficCounters{}
	mergeCounters := func(dst map[string]*TrafficCounters, src map[string]*TrafficCounters) {
		for k, v := range src {
			if v == nil || (v.Up == 0 && v.Down == 0 && v.Hits == 0) {
				continue
			}
			cur, ok := dst[k]
			if !ok {
				cur = &TrafficCounters{}
				dst[k] = cur
			}
			cur.Up += v.Up
			cur.Down += v.Down
			cur.Hits += v.Hits
		}
	}

	if rangeDays == 1 {
		todayKey := now.Format("2006-01-02")
		day := store.Days[todayKey]
		for h := 0; h < 24; h++ {
			hk := time.Date(2000, 1, 1, h, 0, 0, 0, time.UTC).Format("15")
			pt := TrafficSeriesPoint{Label: hk + ":00"}
			if day != nil && day.Hours[hk] != nil {
				pt.Up = day.Hours[hk].Up
				pt.Down = day.Hours[hk].Down
			}
			report.Series = append(report.Series, pt)
		}
		if day != nil {
			report.TotalUp = day.TotalUp
			report.TotalDown = day.TotalDown
			mergeCounters(outboundAgg, day.Outbounds)
			mergeCounters(domainAgg, day.Domains)
		}
	} else {
		for i := rangeDays - 1; i >= 0; i-- {
			d := now.AddDate(0, 0, -i)
			dk := d.Format("2006-01-02")
			pt := TrafficSeriesPoint{Label: d.Format("01-02")}
			if day := store.Days[dk]; day != nil {
				pt.Up = day.TotalUp
				pt.Down = day.TotalDown
				report.TotalUp += day.TotalUp
				report.TotalDown += day.TotalDown
				mergeCounters(outboundAgg, day.Outbounds)
				mergeCounters(domainAgg, day.Domains)
			}
			report.Series = append(report.Series, pt)
		}
	}

	toRanked := func(m map[string]*TrafficCounters, limit int) []TrafficRankItem {
		items := make([]TrafficRankItem, 0, len(m))
		for k, v := range m {
			items = append(items, TrafficRankItem{Name: k, Up: v.Up, Down: v.Down, Hits: v.Hits})
		}
		sort.Slice(items, func(i, j int) bool {
			return (items[i].Up + items[i].Down) > (items[j].Up + items[j].Down)
		})
		if len(items) > limit {
			items = items[:limit]
		}
		return items
	}

	report.TopOutbounds = toRanked(outboundAgg, 20)
	report.TopDomains = toRanked(domainAgg, 40)
	return report
}

func handleQueryTrafficStats(rangeDays int) string {
	if runTime != nil {
		sampleTrafficOnce(time.Now())
	}
	trafficStatsMu.Lock()
	loadTrafficStatsLocked()
	report := buildTrafficStatsReport(trafficStatsData, time.Now(), rangeDays)
	trafficStatsMu.Unlock()
	out, _ := json.Marshal(report)
	return string(out)
}

func handleClearTrafficStats() string {
	trafficStatsMu.Lock()
	trafficStatsData = TrafficStatsStore{Version: 1, Days: map[string]*DayTrafficBucket{}}
	trafficStatsDirty = true
	saveTrafficStatsLocked()
	trafficStatsMu.Unlock()
	return "true"
}
