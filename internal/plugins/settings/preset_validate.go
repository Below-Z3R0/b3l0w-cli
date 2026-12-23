package settings

import (
	"regexp"
	"sort"
	"strings"
)

// Validación propia de un preset de Noctalia. `noctalia config validate` es
// necesario pero NO suficiente: avisa de tipos, enums conocidos y claves
// desconocidas, pero NO de un widget que no existe ni de un `position` fuera
// de enum (medido en la investigación de P9 §5.5). El backend tiene la lista
// de widgets integrados y el enum de `position`, así que valida antes de
// escribir nada: un preset con una barra rota deja el escritorio sin barra.

// integratedWidgets son los 32 widgets integrados de Noctalia 5.8 (doc v5.6.0
// + `noctalia config export full`). Un widget de plugin se acepta con el
// prefijo `plugin:`; una instancia con sufijo numérico (`settings_2`) se
// reconoce por su base (`settings`).
var integratedWidgets = map[string]bool{
	"active_window":    true,
	"audio_visualizer": true,
	"battery":          true,
	"bluetooth":        true,
	"brightness":       true,
	"caffeine":         true,
	"clipboard":        true,
	"clock":            true,
	"control-center":   true,
	"custom_button":    true,
	"keyboard_layout":  true,
	"launcher":         true,
	"lock_keys":        true,
	"media":            true,
	"network":          true,
	"nightlight":       true,
	"notifications":    true,
	"power_profile":    true,
	"privacy":          true,
	"screenshot":       true,
	"session":          true,
	"settings":         true,
	"spacer":           true,
	"sysmon":           true,
	"taskbar":          true,
	"text":             true,
	"theme_mode":       true,
	"tray":             true,
	"volume":           true,
	"wallpaper":        true,
	"weather":          true,
	"workspaces":       true,
}

// barPositions es el enum de `bar.<nombre>.position`.
var barPositions = map[string]bool{
	"top":    true,
	"bottom": true,
	"left":   true,
	"right":  true,
}

// barLanes son las tres listas de widgets de una barra.
var barLanes = []string{"start", "center", "end"}

// instanceSuffix separa una instancia numerada de su base: `settings_2` es
// una instancia de `settings`.
var instanceSuffix = regexp.MustCompile(`_\d+$`)

// widgetBase saca el sufijo numerico de una instancia.
func widgetBase(name string) string {
	return instanceSuffix.ReplaceAllString(name, "")
}

// asTable es un type assertion con nombre: el TOML de Noctalia mezcla tablas
// y listas en la misma clave segun el tipo.
func asTable(value any) (map[string]any, bool) {
	table, ok := value.(map[string]any)
	return table, ok
}

func asList(value any) ([]any, bool) {
	list, ok := value.([]any)
	return list, ok
}

func asString(value any) (string, bool) {
	text, ok := value.(string)
	return text, ok
}

// validatePresetDoc recorre el preset y devuelve el primer problema que
// encuentra. Un preset sin `[bar]` no se valida: no toca las barras.
//
// Reglas (P9 §5.5):
//   - `bar.<nombre>.position` tiene que ser top|bottom|left|right.
//   - cada entrada de `start`/`center`/`end` tiene que ser un string.
//   - `group:<id>` tiene que existir en los `capsule_group` de ESA barra.
//   - el resto tiene que ser un widget integrado (con o sin sufijo `_N`), un
//     widget de plugin (`plugin:<id>`) o una instancia definida en
//     `[widget.<nombre>]` del mismo preset (los widgets propios del usuario).
func validatePresetDoc(doc map[string]any) error {
	if doc == nil {
		return nil
	}
	bar, ok := asTable(doc["bar"])
	if !ok {
		return nil
	}
	barNames := make([]string, 0, len(bar))
	for name, value := range bar {
		if _, isTable := asTable(value); isTable {
			barNames = append(barNames, name)
		}
	}
	// El orden de recorrido no importa al resultado (el primer problema es
	// el mismo), pero un orden estable hace el error reproducible.
	sort.Strings(barNames)
	if _, hasOrder := bar["order"]; !hasOrder && len(barNames) > 0 {
		return Conflictf("preset inválido: [bar] define barras pero no bar.order")
	}
	if order, present := bar["order"]; present {
		list, isList := asList(order)
		if !isList {
			return Conflictf("preset inválido: bar.order no es una lista de barras")
		}
		for index, item := range list {
			if _, isText := asString(item); !isText {
				return Conflictf("preset inválido: bar.order[%d] no es un nombre de barra", index)
			}
		}
	}
	for _, name := range barNames {
		table, _ := asTable(bar[name])
		if err := validateBarTable(doc, name, table); err != nil {
			return err
		}
	}
	return nil
}

// validateBarTable valida una barra: su posicion, sus lanes y sus grupos.
func validateBarTable(doc map[string]any, name string, table map[string]any) error {
	if position, present := table["position"]; present {
		text, isText := asString(position)
		if !isText {
			return Conflictf("preset inválido: bar.%s.position no es un texto", name)
		}
		if !barPositions[text] {
			return Conflictf("preset inválido: bar.%s.position = %q no es una posición válida (top, bottom, left, right)", name, text)
		}
	}
	groups := capsuleGroupIDs(table["capsule_group"])
	for _, lane := range barLanes {
		value, present := table[lane]
		if !present {
			continue
		}
		list, isList := asList(value)
		if !isList {
			return Conflictf("preset inválido: bar.%s.%s no es una lista de widgets", name, lane)
		}
		for index, item := range list {
			entry, isText := asString(item)
			if !isText {
				return Conflictf("preset inválido: bar.%s.%s[%d] no es un texto (widget %v)", name, lane, index, item)
			}
			if err := validateLaneEntry(doc, name, lane, entry, groups); err != nil {
				return err
			}
		}
	}
	return nil
}

// validateLaneEntry valida una entrada de una lane.
func validateLaneEntry(doc map[string]any, barName, lane, entry string, groups map[string]bool) error {
	if strings.HasPrefix(entry, "group:") {
		id := strings.TrimPrefix(entry, "group:")
		if id == "" {
			return Conflictf("preset inválido: bar.%s.%s tiene un grupo sin id", barName, lane)
		}
		if !groups[id] {
			return Conflictf("preset inválido: bar.%s.%s referencia el grupo %q y ese grupo no existe en los capsule_group de la barra", barName, lane, id)
		}
		return nil
	}
	if strings.HasPrefix(entry, "plugin:") {
		if strings.TrimPrefix(entry, "plugin:") == "" {
			return Conflictf("preset inválido: bar.%s.%s tiene un widget de plugin sin id", barName, lane)
		}
		return nil
	}
	base := widgetBase(entry)
	if integratedWidgets[base] {
		return nil
	}
	// Una instancia propia del usuario (`[widget.<nombre>]` en el mismo
	// preset) es valida: es el caso de los widgets de plugin y de los
	// personalizados que Noctalia deja crear desde su config nativa.
	if instance, ok := widgetInstance(doc, entry); ok {
		if kind, present := instance["type"]; present {
			text, isText := asString(kind)
			if !isText {
				return Conflictf("preset inválido: [widget.%s].type no es un texto", entry)
			}
			if text != "" && !integratedWidgets[widgetBase(text)] && !strings.Contains(text, ":") && !strings.HasPrefix(text, "plugin:") {
				return Conflictf("preset inválido: [widget.%s].type = %q no es un widget conocido", entry, text)
			}
		}
		return nil
	}
	return Conflictf("preset inválido: widget desconocido %q en bar.%s.%s (no está en los %d widgets integrados)", entry, barName, lane, len(integratedWidgets))
}

// widgetInstance busca `[widget.<nombre>]` en el documento.
func widgetInstance(doc map[string]any, name string) (map[string]any, bool) {
	widgets, ok := asTable(doc["widget"])
	if !ok {
		return nil, false
	}
	table, ok := asTable(widgets[name])
	return table, ok
}

// capsuleGroupIDs saca los ids de los `[[bar.<nombre>.capsule_group]]`.
func capsuleGroupIDs(value any) map[string]bool {
	ids := map[string]bool{}
	list, ok := asList(value)
	if !ok {
		return ids
	}
	for _, item := range list {
		table, isTable := asTable(item)
		if !isTable {
			continue
		}
		id, isText := asString(table["id"])
		if isText && id != "" {
			ids[id] = true
		}
	}
	return ids
}

// describePresetError deja el error con el prefijo del preset: el panel lo
// muestra tal cual y sin contexto no se sabe que preset fallo.
func describePresetError(id string, err error) error {
	if err == nil {
		return nil
	}
	return Conflictf("el preset %s no se puede aplicar: %s", id, firstLine(err.Error()))
}
