// Package ytmusic habla con el innertube de YouTube Music (cliente WEB_REMIX) y
// controla la reproducción con mpv. Vive fuera del service de Noctalia a
// propósito: parsear un JSON de 1 MB en el callback del service revienta el
// presupuesto de 25 ms y el host deshabilita el plugin.
package ytmusic

// Song es una canción lista para el panel. `Thumb` es una ruta LOCAL: ui.image
// no acepta URLs, así que el CLI baja la portada antes de publicar el feed.
type Song struct {
	VideoID   string `json:"videoId"`
	Title     string `json:"title"`
	Artist    string `json:"artist"`
	Album     string `json:"album,omitempty"`
	Duration  string `json:"duration,omitempty"`
	Seconds   int    `json:"seconds,omitempty"`
	ThumbURL  string `json:"thumbUrl,omitempty"`
	Thumb     string `json:"thumb,omitempty"`
	ChartRank int    `json:"rank,omitempty"`
}

// Feed es lo que devuelve cada pantalla. `Continuation` es el token de la
// página siguiente: sin él no hay paginación infinita y la lista muere en la
// primera página, que es exactamente el bug del plugin original.
type Feed struct {
	Source       string `json:"source"`
	Title        string `json:"title,omitempty"`
	Items        []Song `json:"items"`
	Continuation string `json:"continuation,omitempty"`
	FetchedAt    int64  `json:"fetchedAt"`
}

// Session es la cola viva de una radio. Se persiste porque `next` corre en un
// proceso distinto (y a veces minutos después) del `radio` que la creó.
type Session struct {
	ID           string `json:"id"`
	Seed         string `json:"seed"`
	PlaylistID   string `json:"playlistId"`
	Continuation string `json:"continuation,omitempty"`
	Queue        []Song `json:"queue"`
	Cursor       int    `json:"cursor"`
	CreatedAt    int64  `json:"createdAt"`
}

// PlayerState refleja el proceso de mpv que está sonando ahora.
type PlayerState struct {
	PID      int    `json:"pid"`
	VideoID  string `json:"videoId"`
	Title    string `json:"title"`
	Artist   string `json:"artist"`
	Session  string `json:"session,omitempty"`
	Socket   string `json:"socket"`
	Started  int64  `json:"startedAt"`
	Paused   bool   `json:"paused"`
	Playing  bool   `json:"playing"`
	Position int    `json:"position"`
	Duration int    `json:"duration"`
	Ended    bool   `json:"ended,omitempty"`
	Starting bool   `json:"starting,omitempty"`
	Error    string `json:"error,omitempty"`
}

// NextResult es lo que devuelve `next`: la canción siguiente y el estado de la
// cola después de avanzar.
type NextResult struct {
	Session      string `json:"session"`
	Song         Song   `json:"song"`
	Cursor       int    `json:"cursor"`
	QueueLength  int    `json:"queueLength"`
	FetchedMore  bool   `json:"fetchedMore"`
	Continuation string `json:"continuation,omitempty"`
}

// QueueView es la cola tal como la muestra el panel.
type QueueView struct {
	Session string `json:"session"`
	Seed    string `json:"seed"`
	Items   []Song `json:"items"`
	Cursor  int    `json:"cursor"`
	Updated int64  `json:"updated"`
}
