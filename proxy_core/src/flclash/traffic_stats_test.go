package main

import (
	"testing"
	"time"
)

func TestBuildTrafficStatsReport(t *testing.T) {
	now := time.Date(2027, 1, 2, 14, 0, 0, 0, time.Local)
	today := now.Format("2006-01-02")
	yesterday := now.AddDate(0, 0, -1).Format("2006-01-02")

	store := TrafficStatsStore{
		Version: 1,
		Days: map[string]*DayTrafficBucket{
			today: {
				Date:      today,
				TotalUp:   1000,
				TotalDown: 5000,
				Hours: map[string]*TrafficCounters{
					"14": {Up: 1000, Down: 5000},
				},
				Outbounds: map[string]*TrafficCounters{
					"US-01": {Up: 1000, Down: 5000, Hits: 3},
				},
				Domains: map[string]*TrafficCounters{
					"chatgpt.com": {Up: 800, Down: 4200, Hits: 2},
				},
			},
			yesterday: {
				Date:      yesterday,
				TotalUp:   500,
				TotalDown: 2000,
				Outbounds: map[string]*TrafficCounters{
					"US-01": {Up: 500, Down: 2000, Hits: 1},
				},
				Domains: map[string]*TrafficCounters{
					"youtube.com": {Up: 500, Down: 2000, Hits: 1},
				},
			},
		},
	}

	r1 := buildTrafficStatsReport(store, now, 1)
	if len(r1.Series) != 24 || r1.TotalDown != 5000 || len(r1.TopDomains) != 1 {
		t.Fatalf("unexpected 1-day report: %+v", r1)
	}
	r7 := buildTrafficStatsReport(store, now, 7)
	if len(r7.Series) != 7 || r7.TotalDown != 7000 || len(r7.TopDomains) != 2 {
		t.Fatalf("unexpected 7-day report: %+v", r7)
	}
	if r7.TopDomains[0].Name != "chatgpt.com" {
		t.Fatalf("expected chatgpt.com ranked #1, got %s", r7.TopDomains[0].Name)
	}
}
