pragma Singleton
pragma ComponentBehavior: Bound

// Adapted from https://git.outfoxxed.me/outfoxxed/nixnew

import QtQml.Models
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs
import qs.modules.common

/**
 * Unified MPRIS player resolver shared by Bar, desktop Media widget, and Sidebar Media tab.
 * - Filters phantom/empty/stale players and duplicates.
 * - Debounces pause/stop by 400ms before dropping a player from the Playing set.
 * - Auto-switches: 1 Playing -> immediate; multiple Playing -> user selection if Playing else FIFO.
 * - Manual dropdown selection acts as a soft pin (5s paused/inactive timeout, or cleared on Sidebar reopen).
 */
Singleton {
	id: root

	readonly property int pauseDebounceMs: 400
	readonly property int softPinTimeoutMs: 5000

	property int _stateRevision: 0
	property int _playSeq: 0
	property var _playingSince: ({})
	property var _dropDeadlines: ({})

	property list<MprisPlayer> players: {
		const _ = root._stateRevision
		return Mpris.players.values.filter(player => root.isValidPlayer(player))
	}

	property MprisPlayer trackedPlayer: null
	property MprisPlayer manualPlayer: null
	property MprisPlayer activePlayer: null

	readonly property string preferredPlayerName: Config.options.bar.media.preferredPlayer.trim().toLowerCase()
	readonly property MprisPlayer preferredPlayer: {
		if (preferredPlayerName.length === 0) return null
		const list = root.players
		for (let i = 0; i < list.length; i++) {
			const p = list[i]
			if ((p.identity ?? "").toLowerCase().includes(preferredPlayerName) ||
				(p.desktopEntry ?? "").toLowerCase().includes(preferredPlayerName)) {
				return p
			}
		}
		return null
	}

	signal trackChanged(reverse: bool)

	property bool __reverse: false
	property var activeTrack

	readonly property bool hasActivePlasmaIntegration: Mpris.players.values.some(
		p => p.dbusName?.startsWith("org.mpris.MediaPlayer2.plasma-browser-integration")
	)

	function _playerKey(player) {
		if (!player) return ""
		return String(player.dbusName ?? "").trim()
	}

	function isRealPlayer(player) {
		if (!player) return false
		const bus = String(player.dbusName ?? "").trim()
		if (bus.length === 0) return false
		if (!Config.options.media.filterDuplicatePlayers) {
			return true
		}
		return (
			// Remove native browser buses only if plasma-browser-integration is actually active on D-Bus
			!(hasActivePlasmaIntegration && bus.startsWith("org.mpris.MediaPlayer2.firefox")) &&
			!(hasActivePlasmaIntegration && bus.startsWith("org.mpris.MediaPlayer2.chromium")) &&
			// playerctld just copies other buses and we don't need duplicates
			!bus.startsWith("org.mpris.MediaPlayer2.playerctld") &&
			// Non-instance mpd bus
			!(bus.endsWith(".mpd") && !bus.endsWith("MediaPlayer2.mpd"))
		)
	}

	function isValidPlayer(player) {
		if (!root.isRealPlayer(player)) return false
		const title = String(player.trackTitle ?? "").trim()
		if (title.length > 0) return true
		// Keep a player briefly during a <400ms track-switch blank title if still in Playing debounce
		const key = root._playerKey(player)
		return key.length > 0 && root._playingSince[key] !== undefined
	}

	function _scheduleDebounceTimer() {
		const keys = Object.keys(root._dropDeadlines)
		if (keys.length === 0) {
			debounceTimer.stop()
			return
		}
		const now = Date.now()
		let earliest = Infinity
		for (let i = 0; i < keys.length; i++) {
			const dl = root._dropDeadlines[keys[i]]
			if (dl < earliest) earliest = dl
		}
		debounceTimer.interval = Math.max(10, Math.ceil(earliest - now))
		debounceTimer.restart()
	}

	function _updatePlayerPlayback(player) {
		if (!player) return
		const key = root._playerKey(player)
		if (!key) return

		const playingMap = root._playingSince
		const dropMap = root._dropDeadlines

		if (player.isPlaying && root.isValidPlayer(player)) {
			delete dropMap[key]
			if (playingMap[key] === undefined) {
				root._playSeq += 1
				playingMap[key] = root._playSeq
			}
		} else {
			if (playingMap[key] !== undefined && dropMap[key] === undefined) {
				dropMap[key] = Date.now() + root.pauseDebounceMs
			}
		}

		root._playingSince = playingMap
		root._dropDeadlines = dropMap
		root._scheduleDebounceTimer()
	}

	function _purgePlayer(player) {
		const key = root._playerKey(player)
		if (key) {
			const playingMap = root._playingSince
			const dropMap = root._dropDeadlines
			delete playingMap[key]
			delete dropMap[key]
			root._playingSince = playingMap
			root._dropDeadlines = dropMap
			root._scheduleDebounceTimer()
		}
		if (root.manualPlayer === player) {
			root.manualPlayer = null
			softPinTimer.stop()
		}
		if (root.trackedPlayer === player) {
			root.trackedPlayer = null
		}
	}

	function _pruneStaleKeys() {
		const liveKeys = new Set()
		const raw = Mpris.players.values
		for (let i = 0; i < raw.length; i++) {
			const k = root._playerKey(raw[i])
			if (k) liveKeys.add(k)
		}
		const playingMap = root._playingSince
		const dropMap = root._dropDeadlines
		for (const k of Object.keys(playingMap)) {
			if (!liveKeys.has(k)) delete playingMap[k]
		}
		for (const k of Object.keys(dropMap)) {
			if (!liveKeys.has(k)) delete dropMap[k]
		}
		root._playingSince = playingMap
		root._dropDeadlines = dropMap
	}

	function _resolveActivePlayer() {
		root._pruneStaleKeys()
		const valid = Mpris.players.values.filter(p => root.isValidPlayer(p))
		const validSet = new Set(valid)

		if (root.manualPlayer && !validSet.has(root.manualPlayer)) {
			root.manualPlayer = null
			softPinTimer.stop()
		}
		if (root.trackedPlayer && !validSet.has(root.trackedPlayer)) {
			root.trackedPlayer = null
		}

		const effectivePlaying = []
		for (let i = 0; i < valid.length; i++) {
			const p = valid[i]
			const key = root._playerKey(p)
			if (root._playingSince[key] !== undefined) {
				effectivePlaying.push({ player: p, seq: root._playingSince[key] })
			}
		}
		effectivePlaying.sort((a, b) => a.seq - b.seq)
		const playingPlayers = effectivePlaying.map(item => item.player)

		// Manage soft-pin expiry for manualPlayer
		if (root.manualPlayer) {
			if (playingPlayers.includes(root.manualPlayer)) {
				softPinTimer.stop()
			} else if (!softPinTimer.running) {
				softPinTimer.restart()
			}
		} else {
			softPinTimer.stop()
		}

		let preferred = null
		if (root.preferredPlayerName.length > 0) {
			for (let i = 0; i < valid.length; i++) {
				const p = valid[i]
				if ((p.identity ?? "").toLowerCase().includes(root.preferredPlayerName) ||
					(p.desktopEntry ?? "").toLowerCase().includes(root.preferredPlayerName)) {
					preferred = p
					break
				}
			}
		}

		let next = null
		if (root.manualPlayer) {
			next = root.manualPlayer
		} else if (playingPlayers.length === 1) {
			next = playingPlayers[0]
		} else if (playingPlayers.length > 1) {
			if (preferred && playingPlayers.includes(preferred)) {
				next = preferred
			} else {
				next = playingPlayers[0]
			}
		} else {
			if (root.trackedPlayer && validSet.has(root.trackedPlayer)) {
				next = root.trackedPlayer
			} else if (preferred && validSet.has(preferred)) {
				next = preferred
			} else {
				next = valid[0] ?? null
			}
		}

		if (next) {
			root.trackedPlayer = next
		}
		root._stateRevision += 1
		if (root.activePlayer !== next) {
			root.activePlayer = next
		}
	}

	function selectPlayer(player: MprisPlayer) {
		if (!player || !root.isValidPlayer(player)) {
			root.clearManualPin()
			return
		}
		if (root.activePlayer) {
			const list = root.players
			root.__reverse = list.indexOf(player) < list.indexOf(root.activePlayer)
		} else {
			root.__reverse = false
		}
		root.manualPlayer = player
		root._updatePlayerPlayback(player)
		if (player.isPlaying) {
			softPinTimer.stop()
		} else {
			softPinTimer.restart()
		}
		root._resolveActivePlayer()
	}

	function clearManualPin() {
		if (root.manualPlayer !== null) {
			root.manualPlayer = null
		}
		softPinTimer.stop()
		root._resolveActivePlayer()
	}

	Timer {
		id: debounceTimer
		repeat: false
		onTriggered: {
			const now = Date.now()
			const raw = Mpris.players.values
			const byKey = {}
			for (let i = 0; i < raw.length; i++) {
				const k = root._playerKey(raw[i])
				if (k) byKey[k] = raw[i]
			}

			const playingMap = root._playingSince
			const dropMap = root._dropDeadlines
			for (const key of Object.keys(dropMap)) {
				if (dropMap[key] <= now) {
					delete dropMap[key]
					const p = byKey[key]
					if (!p || !p.isPlaying || String(p.trackTitle ?? "").trim().length === 0) {
						delete playingMap[key]
					}
				}
			}
			root._playingSince = playingMap
			root._dropDeadlines = dropMap
			root._scheduleDebounceTimer()
			root._resolveActivePlayer()
		}
	}

	Timer {
		id: softPinTimer
		interval: root.softPinTimeoutMs
		repeat: false
		onTriggered: {
			if (root.manualPlayer && !root.manualPlayer.isPlaying) {
				root.clearManualPin()
			}
		}
	}

	Connections {
		target: GlobalStates
		function onSidebarLeftOpenChanged() {
			if (GlobalStates.sidebarLeftOpen && root.manualPlayer && !root.manualPlayer.isPlaying) {
				root.clearManualPin()
			}
		}
	}

	onPreferredPlayerNameChanged: root._resolveActivePlayer()
	onHasActivePlasmaIntegrationChanged: root._resolveActivePlayer()

	Instantiator {
		model: Mpris.players

		Connections {
			required property MprisPlayer modelData
			target: modelData

			Component.onCompleted: {
				root._updatePlayerPlayback(modelData)
				root._resolveActivePlayer()
			}

			Component.onDestruction: {
				root._purgePlayer(modelData)
				root._resolveActivePlayer()
			}

			function onPlaybackStateChanged() {
				root._updatePlayerPlayback(modelData)
				root._resolveActivePlayer()
			}

			function onTrackTitleChanged() {
				root._updatePlayerPlayback(modelData)
				root._resolveActivePlayer()
			}
		}
	}

	Connections {
		target: root.activePlayer

		function onPostTrackChanged() {
			root.updateTrack()
		}

		function onTrackArtUrlChanged() {
			if (root.activePlayer?.uniqueId == root.activeTrack?.uniqueId && root.activePlayer?.trackArtUrl != root.activeTrack?.artUrl) {
				const r = root.__reverse
				root.updateTrack()
				root.__reverse = r
			}
		}
	}

	onActivePlayerChanged: this.updateTrack()

	Component.onCompleted: {
		const raw = Mpris.players.values
		for (let i = 0; i < raw.length; i++) {
			root._updatePlayerPlayback(raw[i])
		}
		root._resolveActivePlayer()
	}

	function updateTrack() {
		this.activeTrack = {
			uniqueId: this.activePlayer?.uniqueId ?? 0,
			artUrl: this.activePlayer?.trackArtUrl ?? "",
			title: this.activePlayer?.trackTitle || Translation.tr("Unknown Title"),
			artist: this.activePlayer?.trackArtist || Translation.tr("Unknown Artist"),
			album: this.activePlayer?.trackAlbum || Translation.tr("Unknown Album"),
		}

		this.trackChanged(__reverse)
		this.__reverse = false
	}

	property MprisPlayer lastPausedByUser: null
	property bool isPlaying: this.activePlayer && this.activePlayer.isPlaying
	property bool canTogglePlaying: this.activePlayer?.canTogglePlaying ?? false

	function _playingPlayers() {
		const out = []
		const all = Mpris.players.values
		for (let i = 0; i < all.length; i++) {
			const p = all[i]
			if (p && p.isPlaying) out.push(p)
		}
		return out
	}

	// Strictly pause any currently playing player(s) without ever resuming paused ones.
	function pausePlaying() {
		const playing = root._playingPlayers()
		if (playing.length === 0) return false
		root.lastPausedByUser = playing[0]
		for (let i = 0; i < playing.length; i++) {
			if (playing[i].canPause) playing[i].pause()
			else if (playing[i].canTogglePlaying) playing[i].togglePlaying()
		}
		return true
	}

	// Strictly stop/pause any currently playing player(s) without ever resuming paused ones.
	function stopPlaying() {
		const playing = root._playingPlayers()
		if (playing.length === 0) return false
		root.lastPausedByUser = playing[0]
		for (let i = 0; i < playing.length; i++) {
			if (playing[i].canPause) playing[i].pause()
			else if (playing[i].canControl) playing[i].stop()
		}
		return true
	}

	// Smart play/pause:
	// - If ANY player is currently playing, pause ONLY the playing player(s) (never resume an inactive background video!).
	// - Only when NOTHING is playing, resume the player the user most recently paused (or activePlayer).
	function togglePlaying() {
		if (root.pausePlaying()) return
		const target = (root.lastPausedByUser && Mpris.players.values.includes(root.lastPausedByUser))
			? root.lastPausedByUser
			: root.activePlayer
		if (!target) return
		if (target.canPlay) target.play()
		else if (target.canTogglePlaying) target.togglePlaying()
	}

	readonly property real previousRestartThresholdSec: 3.0
	readonly property int previousDoublePressWindowMs: 3000
	property double _lastPrevRestartMs: 0
	property string _lastPrevTrackKey: ""

	function _smartTarget(player) {
		if (player) return player
		// Prefer a currently playing player so keyboard media keys never hijack a paused browser tab
		const playing = root._playingPlayers()
		if (playing.length > 0) {
			if (root.activePlayer && playing.includes(root.activePlayer)) return root.activePlayer
			return playing[0]
		}
		if (root.lastPausedByUser && Mpris.players.values.includes(root.lastPausedByUser)) {
			return root.lastPausedByUser
		}
		return root.activePlayer
	}

	property bool canGoPrevious: this.activePlayer?.canGoPrevious ?? false
	function previousFor(player) {
		const target = root._smartTarget(player)
		if (!target) return
		const now = Date.now()
		const trackKey = `${root._playerKey(target)}|${String(target.trackTitle ?? "")}|${String(target.trackArtist ?? "")}`
		const pos = Number(target.position ?? 0)
		const withinDoublePress = (now - root._lastPrevRestartMs) <= root.previousDoublePressWindowMs
			&& root._lastPrevTrackKey === trackKey

		// Spotify-style Previous timing:
		// - If > 3s into the track (and not a quick second press after restarting), restart from 0:00.
		// - If <= 3s into the track OR pressed again within 3s of restarting, jump to the previous track.
		if (!withinDoublePress && target.canSeek && isFinite(pos) && pos > root.previousRestartThresholdSec) {
			root._lastPrevRestartMs = now
			root._lastPrevTrackKey = trackKey
			target.position = 0
			target.positionChanged()
			return
		}

		root._lastPrevRestartMs = 0
		root._lastPrevTrackKey = ""
		this.__reverse = true
		// When Repeat-One (Track) is active, players like rox restart the same song
		// on Previous/Next; switch to Playlist loop first so the user actually changes tracks.
		if (target.loopSupported && target.loopState === MprisLoopState.Track) {
			target.loopState = MprisLoopState.Playlist
		}
		if (target.canGoPrevious) {
			target.previous()
		}
	}
	function previous() {
		this.previousFor(null)
	}

	property bool canGoNext: this.activePlayer?.canGoNext ?? false
	function nextFor(player) {
		const target = root._smartTarget(player)
		if (!target) return
		root._lastPrevRestartMs = 0
		root._lastPrevTrackKey = ""
		this.__reverse = false
		if (target.loopSupported && target.loopState === MprisLoopState.Track) {
			target.loopState = MprisLoopState.Playlist
		}
		if (target.canGoNext) {
			target.next()
		}
	}
	function next() {
		this.nextFor(null)
	}

	property bool canChangeVolume: this.activePlayer && this.activePlayer.volumeSupported && this.activePlayer.canControl

	property bool loopSupported: this.activePlayer && this.activePlayer.loopSupported && this.activePlayer.canControl
	property var loopState: this.activePlayer?.loopState ?? MprisLoopState.None
	function setLoopState(loopState: var) {
		if (this.loopSupported) {
			this.activePlayer.loopState = loopState
		}
	}

	property bool shuffleSupported: this.activePlayer && this.activePlayer.shuffleSupported && this.activePlayer.canControl
	property bool hasShuffle: this.activePlayer?.shuffle ?? false
	function setShuffle(shuffle: bool) {
		if (this.shuffleSupported) {
			this.activePlayer.shuffle = shuffle
		}
	}

	function setActivePlayer(player: MprisPlayer) {
		root.selectPlayer(player ?? root.players[0] ?? null)
	}

	IpcHandler {
		target: "mpris"

		function pauseAll(): void {
			for (const player of Mpris.players.values) {
				if (player.canPause) player.pause()
			}
		}

		function pause(): void { root.pausePlaying() }
		function stop(): void { root.stopPlaying() }
		function playPause(): void { root.togglePlaying() }
		function previous(): void { root.previous() }
		function next(): void { root.next() }
	}
}
