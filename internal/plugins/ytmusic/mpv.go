package ytmusic

import (
	"bufio"
	"encoding/json"
	"fmt"
	"net"
	"strconv"
	"time"
)

// ── IPC de mpv ───────────────────────────────────────────────────────────

func ipcCommand(socket string, command []any) (map[string]any, error) {
	conn, err := net.DialTimeout("unix", socket, 1200*time.Millisecond)
	if err != nil {
		return nil, err
	}
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(1500 * time.Millisecond))
	payload, err := json.Marshal(map[string]any{"command": command})
	if err != nil {
		return nil, err
	}
	if _, err := conn.Write(append(payload, '\n')); err != nil {
		return nil, err
	}
	reader := bufio.NewReader(conn)
	for {
		line, err := reader.ReadBytes('\n')
		if err != nil {
			return nil, err
		}
		var decoded map[string]any
		if json.Unmarshal(line, &decoded) != nil {
			continue
		}
		// mpv manda eventos por el mismo socket: se descartan hasta la respuesta.
		if _, isEvent := decoded["event"]; isEvent {
			continue
		}
		if status := asString(decoded["error"]); status != "" && status != "success" {
			return nil, fmt.Errorf("mpv: %s", status)
		}
		return decoded, nil
	}
}

func ipcNumber(socket, property string) (float64, error) {
	response, err := ipcCommand(socket, []any{"get_property", property})
	if err != nil {
		return 0, err
	}
	switch value := response["data"].(type) {
	case float64:
		return value, nil
	case int:
		return float64(value), nil
	case string:
		parsed, err := strconv.ParseFloat(value, 64)
		if err != nil {
			return 0, fmt.Errorf("mpv: %s no es un número", property)
		}
		return parsed, nil
	}
	return 0, fmt.Errorf("mpv: %s no está disponible todavía", property)
}

func ipcBool(socket, property string) (bool, error) {
	response, err := ipcCommand(socket, []any{"get_property", property})
	if err != nil {
		return false, err
	}
	value, ok := response["data"].(bool)
	if !ok {
		return false, fmt.Errorf("mpv: %s no es booleano", property)
	}
	return value, nil
}
