extends RefCounted
## Holding exit brakes until four consecutive stopped ticks. A normal release
## preserves a queued exit. Pause, reset and loss of ownership always cancel.
const STOP_TICKS := 4
enum Phase { IDLE, BRAKING, QUEUED, ATTEMPTED }
var _phase := Phase.IDLE
var _ticks := 0
var _released := false
var active: bool:
	get: return _phase != Phase.IDLE

func begin() -> bool:
	if active:
		return false
	_phase = Phase.BRAKING
	return true

func end(canceled: bool) -> void:
	if _phase == Phase.QUEUED and not canceled:
		_released = true
		return
	_phase = Phase.IDLE
	_ticks = 0
	_released = false

func tick(stopped: bool) -> bool:
	if _phase != Phase.BRAKING:
		return false
	_ticks = _ticks + 1 if stopped else 0
	if _ticks < STOP_TICKS:
		return false
	_phase = Phase.QUEUED
	return true

func consume(stopped: bool) -> bool:
	if _phase != Phase.QUEUED:
		return false
	_phase = Phase.ATTEMPTED if stopped else Phase.BRAKING
	_ticks = 0
	if _released:
		end(true)
	return stopped
