# Locale — the localization layer (Part 21 / 1.4).
#
# UI strings are authored in English and routed through Locale.t(); the active
# language (persisted in GameSettings as "language") selects a translation
# dictionary keyed by the English source string. Unknown strings fall back to
# the English text, so coverage can grow incrementally without breaking the UI.
#
# Shipping languages: English ("en", identity) and German ("de"). Adding a
# language is a new dictionary entry here — no engine changes.

class_name Locale
extends RefCounted

static var _language: String = "en"

const LANGUAGES: Array = ["en", "de"]
const LANGUAGE_NAMES: Dictionary = {"en": "English", "de": "Deutsch"}

const DE: Dictionary = {
    # Lobby
    "Version %s — skirmish setup": "Version %s — Gefechtsaufstellung",
    "Mode": "Modus",
    "Campaign mission": "Kampagnenmission",
    "Your faction": "Deine Fraktion",
    "Enemy faction": "Gegnerische Fraktion",
    "Terrain": "Gelände",
    "Map size": "Kartengröße",
    "Map seed": "Karten-Seed",
    "AI difficulty": "KI-Schwierigkeit",
    "AI personality": "KI-Persönlichkeit",
    "Opponents": "Gegner",
    "Starting credits": "Startguthaben",
    "Match options": "Partieoptionen",
    "Saved game (load mode)": "Spielstand (Lademodus)",
    "Port (host/join)": "Port (Host/Beitritt)",
    "Host address (join)": "Host-Adresse (Beitritt)",
    "START": "START",
    "START MATCH": "PARTIE STARTEN",
    "START MISSION": "MISSION STARTEN",
    "OPTIONS": "OPTIONEN",
    "MODS": "MODS",
    "CANCEL": "ABBRECHEN",
    "CLOSE": "SCHLIESSEN",
    "Crates": "Kisten",
    "Shroud regrowth": "Nebel kehrt zurück",
    "Fullscreen": "Vollbild",
    "Master volume": "Gesamtlautstärke",
    "Effects volume": "Effektlautstärke",
    "Voice volume": "Sprachlautstärke",
    "Music volume": "Musiklautstärke",
    "Camera pan speed": "Kamerageschwindigkeit",
    "Language": "Sprache",
    "HOTKEYS (click, then press a key)": "TASTENBELEGUNG (klicken, dann Taste drücken)",
    "Stop units": "Einheiten anhalten",
    "Cycle stance": "Verhalten wechseln",
    "Select army": "Armee auswählen",
    "Center on base": "Auf Basis zentrieren",
    "Direct control": "Direktsteuerung",
    "Press a key...": "Taste drücken...",
    # HUD panels
    "CONSTRUCTION": "BAUHOF",
    "OBJECTIVES": "MISSIONSZIELE",
    "OBSERVER": "BEOBACHTER",
    "MATCH RESULTS": "GEFECHTSERGEBNIS",
    "GAME MENU": "SPIELMENÜ",
    "PLAY AGAIN": "NOCHMAL SPIELEN",
    "MAIN MENU": "HAUPTMENÜ",
    "RESUME  [Esc]": "FORTSETZEN  [Esc]",
    "SAVE GAME  [F5]": "SPIEL SPEICHERN  [F5]",
    "SAVE REPLAY & QUIT": "REPLAY SPEICHERN & BEENDEN",
    "PLACE": "PLATZIEREN",
    "Idle — select a structure": "Bereit — Gebäude wählen",
    "REPAIR": "REPARIEREN",
    "STOP REPAIR": "REPARATUR STOPPEN",
    "SELL (50%)": "VERKAUFEN (50%)",
    "DEPLOY": "ENTFALTEN",
    "UNLOAD": "ENTLADEN",
    "CANCEL LAST (refund)": "LETZTES ABBRECHEN (Erstattung)",
    "RESEARCH NEXT TECH TIER": "NÄCHSTE TECHNIKSTUFE ERFORSCHEN",
    # Banners and alerts
    "VICTORY": "SIEG",
    "DEFEAT": "NIEDERLAGE",
    "STALEMATE": "PATT",
    "OUT OF SYNC": "NICHT SYNCHRON",
    "WAITING FOR NETWORK...": "WARTE AUF NETZWERK...",
    "BASE UNDER ATTACK   [Space] to view": "BASIS UNTER BESCHUSS   [Leertaste] ansehen",
    "SUPERWEAPON LAUNCH DETECTED": "SUPERWAFFENSTART ENTDECKT",
    "WARNING — ENEMY SUPERWEAPON CHARGING: %d%%": "WARNUNG — FEINDLICHE SUPERWAFFE LÄDT: %d%%",
    "PLAYER %d WINS": "SPIELER %d GEWINNT",
}


static func set_language(code: String) -> void:
    if LANGUAGES.has(code):
        _language = code
    else:
        _language = "en"


static func current_language() -> String:
    return _language


# Translate an English source string into the active language (identity for
# English or any string without a translation yet).
static func t(text: String) -> String:
    if _language == "de":
        return String(DE.get(text, text))
    return text