package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/dop251/goja"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/log"
	"gopkg.in/yaml.v3"
)

const (
	jsOverrideFileName = "js_override.json"
	jsExecTimeout      = 1500 * time.Millisecond
	jsMaxLogLines      = 40
	jsMaxPreviewBytes  = 16000
)

type JsOverrideConfig struct {
	Enabled   bool   `json:"enabled"`
	Script    string `json:"script"`
	UpdatedAt int64  `json:"updatedAt"`
}

type JsOverrideTestResult struct {
	Ok          bool     `json:"ok"`
	Error       string   `json:"error,omitempty"`
	Logs        []string `json:"logs"`
	ProxyCount  int      `json:"proxyCount"`
	RuleCount   int      `json:"ruleCount"`
	PreviewYaml string   `json:"previewYaml"`
}

var (
	jsOverrideMu        sync.RWMutex
	jsOverrideLastError string
)

func jsOverrideStorePath() string {
	home := constant.Path.HomeDir()
	if home == "" {
		return ""
	}
	return filepath.Join(home, jsOverrideFileName)
}

func loadJsOverrideConfig() JsOverrideConfig {
	path := jsOverrideStorePath()
	if path == "" {
		return JsOverrideConfig{}
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return JsOverrideConfig{}
	}
	var cfg JsOverrideConfig
	if err := json.Unmarshal(data, &cfg); err != nil {
		return JsOverrideConfig{}
	}
	return cfg
}

func saveJsOverrideConfig(cfg JsOverrideConfig) error {
	path := jsOverrideStorePath()
	if path == "" {
		return errors.New("核心目录尚未初始化")
	}
	cfg.UpdatedAt = time.Now().UnixMilli()
	data, err := json.MarshalIndent(cfg, "", "  ")
	if err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, data, 0600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

// runJsOverrideOnYaml executes a Clash Verge / Mihomo Party compatible
// `function main(config, profileName) { return config; }` script on raw YAML
// bytes using a sandboxed goja runtime with a hard 1.5s interrupt timeout.
func runJsOverrideOnYaml(rawYaml []byte, script string, profileName string) ([]byte, []string, error) {
	trimmed := strings.TrimSpace(script)
	if trimmed == "" {
		return rawYaml, nil, nil
	}

	var configObj map[string]any
	if err := yaml.Unmarshal(rawYaml, &configObj); err != nil {
		return nil, nil, fmt.Errorf("解析原配置 YAML 失败: %w", err)
	}
	if configObj == nil {
		configObj = map[string]any{}
	}

	vm := goja.New()
	logs := make([]string, 0, 8)
	appendLog := func(prefix string, call goja.FunctionCall) goja.Value {
		if len(logs) >= jsMaxLogLines {
			return goja.Undefined()
		}
		parts := make([]string, 0, len(call.Arguments))
		for _, arg := range call.Arguments {
			parts = append(parts, arg.String())
		}
		line := strings.Join(parts, " ")
		if prefix != "" {
			line = prefix + " " + line
		}
		if len(line) > 300 {
			line = line[:300] + "..."
		}
		logs = append(logs, line)
		return goja.Undefined()
	}

	consoleObj := vm.NewObject()
	_ = consoleObj.Set("log", func(call goja.FunctionCall) goja.Value { return appendLog("", call) })
	_ = consoleObj.Set("info", func(call goja.FunctionCall) goja.Value { return appendLog("[INFO]", call) })
	_ = consoleObj.Set("warn", func(call goja.FunctionCall) goja.Value { return appendLog("[WARN]", call) })
	_ = consoleObj.Set("error", func(call goja.FunctionCall) goja.Value { return appendLog("[ERR]", call) })
	_ = vm.Set("console", consoleObj)

	timer := time.AfterFunc(jsExecTimeout, func() {
		vm.Interrupt("JS 覆写脚本执行超时（超过 1.5 秒）")
	})
	defer timer.Stop()

	if _, err := vm.RunString(trimmed); err != nil {
		return nil, logs, fmt.Errorf("脚本语法/执行错误: %w", err)
	}

	mainVal := vm.Get("main")
	mainFn, ok := goja.AssertFunction(mainVal)
	if !ok {
		return nil, logs, errors.New("脚本中未找到 function main(config) 入口函数")
	}

	retVal, err := mainFn(goja.Undefined(), vm.ToValue(configObj), vm.ToValue(profileName))
	if err != nil {
		return nil, logs, fmt.Errorf("main(config) 执行异常: %w", err)
	}

	exported := retVal.Export()
	outMap, ok := exported.(map[string]any)
	if !ok || outMap == nil {
		return nil, logs, errors.New("main(config) 必须返回修改后的配置对象")
	}

	outBytes, err := yaml.Marshal(outMap)
	if err != nil {
		return nil, logs, fmt.Errorf("序列化覆写后的 YAML 失败: %w", err)
	}
	return outBytes, logs, nil
}

// applyActiveJsOverride runs the saved JS override if enabled. Any runtime
// error is recorded for diagnostics and falls back to the original bytes so a
// broken user script never locks out VPN connectivity.
func applyActiveJsOverride(rawYaml []byte, profileId string) []byte {
	cfg := loadJsOverrideConfig()
	if !cfg.Enabled || strings.TrimSpace(cfg.Script) == "" {
		jsOverrideMu.Lock()
		jsOverrideLastError = ""
		jsOverrideMu.Unlock()
		return rawYaml
	}
	modified, logs, err := runJsOverrideOnYaml(rawYaml, cfg.Script, profileId)
	if err != nil {
		jsOverrideMu.Lock()
		jsOverrideLastError = err.Error()
		jsOverrideMu.Unlock()
		log.Warnln("[JsOverride] failed on profile=%s, keeping original config: %v", profileId, err)
		return rawYaml
	}
	jsOverrideMu.Lock()
	jsOverrideLastError = ""
	jsOverrideMu.Unlock()
	if len(logs) > 0 {
		log.Infoln("[JsOverride] applied profile=%s logs=%d", profileId, len(logs))
	}
	return modified
}

func handleGetJsOverride() string {
	cfg := loadJsOverrideConfig()
	jsOverrideMu.RLock()
	lastErr := jsOverrideLastError
	jsOverrideMu.RUnlock()
	payload := map[string]any{
		"enabled":   cfg.Enabled,
		"script":    cfg.Script,
		"updatedAt": cfg.UpdatedAt,
		"lastError": lastErr,
	}
	b, _ := json.Marshal(payload)
	return string(b)
}

func handleSetJsOverride(rawParams string) string {
	var req struct {
		Enabled bool   `json:"enabled"`
		Script  string `json:"script"`
	}
	if err := json.Unmarshal([]byte(rawParams), &req); err != nil {
		return "参数解析失败: " + err.Error()
	}
	if req.Enabled && strings.TrimSpace(req.Script) != "" {
		// Validate syntax & main() presence on a minimal sample config before saving.
		sample := []byte("mode: rule\nproxies: []\nproxy-groups: []\nrules:\n  - MATCH,DIRECT\n")
		if _, _, err := runJsOverrideOnYaml(sample, req.Script, "validate"); err != nil {
			return err.Error()
		}
	}
	if err := saveJsOverrideConfig(JsOverrideConfig{
		Enabled: req.Enabled,
		Script:  req.Script,
	}); err != nil {
		return err.Error()
	}
	return ""
}

func handleTestJsOverride(rawParams string) string {
	var req struct {
		ProfileId string `json:"profileId"`
		Script    string `json:"script"`
	}
	if err := json.Unmarshal([]byte(rawParams), &req); err != nil {
		out, _ := json.Marshal(JsOverrideTestResult{Ok: false, Error: "参数错误"})
		return string(out)
	}
	var baseYaml []byte
	if req.ProfileId != "" {
		p := getProfilePath(req.ProfileId + "/runtime")
		if data, err := os.ReadFile(p); err == nil {
			baseYaml = data
		} else {
			p2 := getProfilePath(req.ProfileId + "/config")
			if data2, err2 := os.ReadFile(p2); err2 == nil {
				baseYaml = data2
			}
		}
	}
	if len(baseYaml) == 0 {
		baseYaml = []byte("mode: rule\nproxies: []\nproxy-groups: []\nrules:\n  - MATCH,DIRECT\n")
	}

	outYaml, logs, err := runJsOverrideOnYaml(baseYaml, req.Script, req.ProfileId)
	if err != nil {
		out, _ := json.Marshal(JsOverrideTestResult{
			Ok:    false,
			Error: err.Error(),
			Logs:  logs,
		})
		return string(out)
	}

	var parsed map[string]any
	_ = yaml.Unmarshal(outYaml, &parsed)
	proxyCount := 0
	ruleCount := 0
	if list, ok := parsed["proxies"].([]any); ok {
		proxyCount = len(list)
	}
	if list, ok := parsed["rules"].([]any); ok {
		ruleCount = len(list)
	}

	preview := string(outYaml)
	if len(preview) > jsMaxPreviewBytes {
		preview = preview[:jsMaxPreviewBytes] + "\n# ... (预览已截断)"
	}
	out, _ := json.Marshal(JsOverrideTestResult{
		Ok:          true,
		Logs:        logs,
		ProxyCount:  proxyCount,
		RuleCount:   ruleCount,
		PreviewYaml: preview,
	})
	return string(out)
}
