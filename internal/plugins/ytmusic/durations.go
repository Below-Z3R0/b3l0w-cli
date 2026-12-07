package ytmusic

import (
	"context"
	"fmt"
	"strconv"
	"strings"
	"sync"
)

const playerURL = "https://music.youtube.com/youtubei/v1/player?prettyPrint=false"

// maxDurationSeconds es el techo de una duración: un año. Un `lengthText`
// enorme (viene de la red) desbordaba el int y devolvía segundos negativos o
// absurdos (Y12); con el techo no hay forma de desbordar.
const maxDurationSeconds = 366 * 24 * 60 * 60

// durationToSeconds convierte "3:45" o "1:02:03" a segundos.
//
// Una duración que no es un número devuelve 0, como las demás entradas raras.
// Una duración absurda (más larga que un año) también: el panel nunca muestra
// un número negativo ni un overflow (Y12).
func durationToSeconds(text string) int {
	text = strings.TrimSpace(text)
	if text == "" {
		return 0
	}
	parts := strings.Split(text, ":")
	total := int64(0)
	for _, part := range parts {
		n := int64(0)
		found := false
		for _, r := range part {
			if r < '0' || r > '9' {
				return 0
			}
			n = n*10 + int64(r-'0')
			if n > maxDurationSeconds {
				return 0
			}
			found = true
		}
		if !found {
			return 0
		}
		total = total*60 + n
		if total > maxDurationSeconds {
			return 0
		}
	}
	return int(total)
}

// EnrichDurations completa la duración de las canciones que no la traen.
//
// Las estanterías de la página de inicio ("Quick picks") publican título,
// artista y portada, pero NO la duración: sin este paso la fila de Home se ve
// con el tiempo vacío aunque Charts y Search sí lo muestren. Se pide el
// metadata de cada video en paralelo y se corta en `limit` para no hacer 50
// llamadas por pantalla.
func EnrichDurations(ctx context.Context, c *Client, songs []Song, limit int) []Song {
	if len(songs) == 0 || limit <= 0 {
		return songs
	}
	if limit > len(songs) {
		limit = len(songs)
	}
	sem := make(chan struct{}, 6)
	var wait sync.WaitGroup
	var mutex sync.Mutex
	for index := 0; index < limit; index++ {
		if songs[index].Seconds > 0 {
			continue
		}
		wait.Add(1)
		sem <- struct{}{}
		go func(index int) {
			defer wait.Done()
			defer func() { <-sem }()
			seconds, err := videoSeconds(ctx, c, songs[index].VideoID)
			if err != nil || seconds <= 0 {
				return
			}
			mutex.Lock()
			songs[index].Seconds = seconds
			songs[index].Duration = clockOf(seconds)
			mutex.Unlock()
		}(index)
	}
	wait.Wait()
	return songs
}

func videoSeconds(ctx context.Context, c *Client, videoID string) (int, error) {
	if videoID == "" {
		return 0, fmt.Errorf("player: falta el videoId")
	}
	payload, err := c.PostRaw(ctx, playerURL, c.Body(map[string]any{
		"videoId":     videoID,
		"isAudioOnly": true,
	}))
	if err != nil {
		return 0, err
	}
	details := asMap(payload["videoDetails"])
	raw := asString(details["lengthSeconds"])
	if raw == "" {
		return 0, fmt.Errorf("player %s: sin lengthSeconds", videoID)
	}
	seconds, err := strconv.Atoi(raw)
	if err != nil {
		return 0, fmt.Errorf("player %s: lengthSeconds inválido (%q)", videoID, raw)
	}
	return seconds, nil
}

// clockOf formatea los segundos como reloj del panel: "3:45", y "1:02:03"
// cuando hay horas. Devuelve "" para 0 o negativos: la duración desconocida no
// se muestra como 0:00.
func clockOf(seconds int) string {
	if seconds <= 0 {
		return ""
	}
	return Clock(seconds)
}

// Clock formatea los segundos como reloj. Es el reloj del panel: con horas
// ("1:02:03"), y "0:00" para 0 o negativos.
//
// clockOf no se puede usar desde el CLI (no está exportado) y el CLI tenía su
// propio reloj, que mostraba "62:03" para una hora de pista (Y15). Ahora los
// dos usan el mismo.
func Clock(seconds int) string {
	if seconds < 0 {
		seconds = 0
	}
	hours := seconds / 3600
	minutes := (seconds % 3600) / 60
	if hours > 0 {
		return fmt.Sprintf("%d:%02d:%02d", hours, minutes, seconds%60)
	}
	return fmt.Sprintf("%d:%02d", minutes, seconds%60)
}
