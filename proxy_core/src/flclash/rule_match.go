package main

import (
	"context"
	"encoding/json"
	"net/netip"
	"strings"
	"time"

	"github.com/metacubex/mihomo/component/resolver"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
)

type RuleMatchRequest struct {
	Target  string `json:"target"`
	Port    uint16 `json:"port"`
	Network string `json:"network"`
}

type RuleMatchResponse struct {
	Matched     bool     `json:"matched"`
	Mode        string   `json:"mode"`
	Target      string   `json:"target"`
	Port        uint16   `json:"port"`
	Network     string   `json:"network"`
	ResolvedIP  string   `json:"resolvedIp"`
	RuleType    string   `json:"ruleType"`
	RulePayload string   `json:"rulePayload"`
	RuleLine    string   `json:"ruleLine"`
	Adapter     string   `json:"adapter"`
	FinalNode   string   `json:"finalNode"`
	Chain       []string `json:"chain"`
	Error       string   `json:"error,omitempty"`
}

func normalizeRuleTarget(raw string) (string, uint16) {
	cleaned := strings.TrimSpace(raw)
	if cleaned == "" {
		return "", 0
	}
	if idx := strings.Index(cleaned, "://"); idx >= 0 {
		cleaned = cleaned[idx+3:]
	}
	if idx := strings.IndexAny(cleaned, "/?#"); idx >= 0 {
		cleaned = cleaned[:idx]
	}
	cleaned = strings.TrimSpace(cleaned)
	// Handle [ipv6]:port or host:port
	if strings.HasPrefix(cleaned, "[") {
		if closeIdx := strings.Index(cleaned, "]"); closeIdx > 0 {
			host := cleaned[1:closeIdx]
			rest := cleaned[closeIdx+1:]
			if strings.HasPrefix(rest, ":") {
				if p := anyToInt(rest[1:]); p > 0 && p <= 65535 {
					return host, uint16(p)
				}
			}
			return host, 0
		}
	}
	// Bare IPv6 address (contains multiple colons)
	if strings.Count(cleaned, ":") == 1 {
		parts := strings.SplitN(cleaned, ":", 2)
		if p := anyToInt(parts[1]); p > 0 && p <= 65535 {
			return strings.TrimSpace(parts[0]), uint16(p)
		}
	}
	return cleaned, 0
}

func unwrapAdapterChain(start constant.Proxy, metadata *constant.Metadata) ([]string, string) {
	if start == nil {
		return nil, ""
	}
	chain := []string{start.Name()}
	current := start
	for depth := 0; depth < 12; depth++ {
		next := current.Unwrap(metadata, false)
		if next == nil || next.Name() == current.Name() {
			break
		}
		chain = append(chain, next.Name())
		current = next
	}
	return chain, chain[len(chain)-1]
}

func handleRuleMatch(paramsString string) string {
	var req RuleMatchRequest
	if err := json.Unmarshal([]byte(paramsString), &req); err != nil {
		out, _ := json.Marshal(RuleMatchResponse{Error: "参数格式错误"})
		return string(out)
	}
	host, extractedPort := normalizeRuleTarget(req.Target)
	if host == "" {
		out, _ := json.Marshal(RuleMatchResponse{Error: "请输入域名或 IP 地址"})
		return string(out)
	}
	port := req.Port
	if port == 0 {
		if extractedPort > 0 {
			port = extractedPort
		} else {
			port = 443
		}
	}
	netType := constant.TCP
	netLabel := "tcp"
	if strings.EqualFold(strings.TrimSpace(req.Network), "udp") {
		netType = constant.UDP
		netLabel = "udp"
	}

	metadata := &constant.Metadata{
		NetWork: netType,
		Type:    constant.INNER,
		DstPort: port,
	}
	if ip, err := netip.ParseAddr(host); err == nil {
		metadata.DstIP = ip.Unmap()
	} else {
		metadata.Host = strings.TrimSuffix(strings.ToLower(host), ".")
	}

	mode := tunnel.Mode()
	resp := RuleMatchResponse{
		Mode:    mode.String(),
		Target:  host,
		Port:    port,
		Network: netLabel,
	}

	proxies := tunnel.Proxies()
	if mode == tunnel.Direct {
		resp.Matched = true
		resp.RuleType = "MODE"
		resp.RulePayload = "direct"
		resp.RuleLine = "全局直连模式 (DIRECT)"
		resp.Adapter = "DIRECT"
		resp.FinalNode = "DIRECT"
		resp.Chain = []string{"DIRECT"}
		out, _ := json.Marshal(resp)
		return string(out)
	}

	if mode == tunnel.Global {
		resp.Matched = true
		resp.RuleType = "MODE"
		resp.RulePayload = "global"
		resp.RuleLine = "全局代理模式 (GLOBAL)"
		resp.Adapter = "GLOBAL"
		if globalProxy, ok := proxies["GLOBAL"]; ok && globalProxy != nil {
			resp.Chain, resp.FinalNode = unwrapAdapterChain(globalProxy, metadata)
		} else {
			resp.Chain = []string{"GLOBAL"}
			resp.FinalNode = "GLOBAL"
		}
		out, _ := json.Marshal(resp)
		return string(out)
	}

	// Rule mode: evaluate Mihomo rules in order with lazy DNS resolution for IP rules.
	resolved := metadata.DstIP.IsValid()
	helper := constant.RuleMatchHelper{
		ResolveIP: func() {
			if resolved || metadata.Host == "" {
				return
			}
			resolved = true
			ctx, cancel := context.WithTimeout(context.Background(), 2500*time.Millisecond)
			defer cancel()
			if ip, err := resolver.ResolveIP(ctx, metadata.Host); err == nil && ip.IsValid() {
				metadata.DstIP = ip.Unmap()
			}
		},
	}

	rules := tunnel.Rules()
	for _, rule := range rules {
		if matched, adapterName := rule.Match(metadata, helper); matched {
			proxy, ok := proxies[adapterName]
			if !ok || proxy == nil {
				continue
			}
			if proxy.Type() == constant.Pass {
				continue
			}
			resp.Matched = true
			resp.RuleType = rule.RuleType().String()
			resp.RulePayload = rule.Payload()
			if resp.RulePayload != "" {
				resp.RuleLine = resp.RuleType + "," + resp.RulePayload + "," + adapterName
			} else {
				resp.RuleLine = resp.RuleType + "," + adapterName
			}
			resp.Adapter = adapterName
			resp.Chain, resp.FinalNode = unwrapAdapterChain(proxy, metadata)
			break
		}
	}

	if metadata.DstIP.IsValid() {
		resp.ResolvedIP = metadata.DstIP.String()
	}
	if !resp.Matched {
		resp.RuleType = "DEFAULT"
		resp.RuleLine = "未命中任何规则，回退 DIRECT"
		resp.Adapter = "DIRECT"
		resp.FinalNode = "DIRECT"
		resp.Chain = []string{"DIRECT"}
	}

	out, _ := json.Marshal(resp)
	return string(out)
}
