package main

import (
	"reflect"
	"testing"
)

func TestNormalizeSystemDnsServers(t *testing.T) {
	input := " 223.5.5.5 , 2400:3200::1 , [2402:4e00::]:53 , 172.19.0.2 , fdfe:dcba:9876::2 , [fdfe:dcba:9876::2]:53 , 127.0.0.1 , ::1 , 223.5.5.5:53 , 119.29.29.29:5353 "
	got := normalizeSystemDnsServers(input)
	want := []string{
		"223.5.5.5:53",
		"[2400:3200::1]:53",
		"[2402:4e00::]:53",
		"119.29.29.29:5353",
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("normalizeSystemDnsServers() = %#v, want %#v", got, want)
	}
}
