extends RefCounted
## Experimental wolf-only poses. Contact timing and deformation still require visual review.

static func all() -> Dictionary:
	return {
		"grab_bite": {"length": 0.9, "from": "attack", "keys": [
			[0.18, {"neck": [6, 0, 0], "head": [4, 0, 0], "jaw": [-16, 0, 0]}],
			[0.45, {"neck": [-10, 0, 0], "head": [-5, 0, 0], "jaw": [-22, 0, 0]}],
			[0.58, {"neck": [-6, 0, 0], "head": [-3, 0, 0], "jaw": [-3, 0, 0]}]]},
		"hold_drag": {"length": 0.9, "keys": [
			[0.12, {"neck": [-8, 0, 0], "head": [-6, 0, 0], "jaw": [-3, 0, 0], "spine": [-4, 0, 0]}],
			[0.4, {"neck": [-4, -5, 0], "head": [-4, -7, 0], "jaw": [-3, 0, 0], "spine": [3, 0, 0], "hl_thigh": [12, 0, 0], "hr_thigh": [12, 0, 0]}],
			[0.7, {"neck": [-4, 5, 0], "head": [-4, 7, 0], "jaw": [-3, 0, 0], "spine": [2, 0, 0]}]]},
		"held_struggle": {"length": 0.9, "keys": [
			[0.12, {"spine": [-3, 0, 4], "neck": [8, -8, 0], "head": [10, -8, 0], "jaw": [-12, 0, 0], "fl_upper": [-8, 0, 0], "fr_upper": [8, 0, 0]}],
			[0.4, {"spine": [2, 0, -5], "neck": [6, 8, 0], "head": [8, 8, 0], "fl_upper": [8, 0, 0], "fr_upper": [-8, 0, 0], "tail0": [0, -10, 0]}],
			[0.7, {"spine": [0, 0, 3], "neck": [3, -4, 0], "head": [5, -4, 0], "tail0": [0, 10, 0]}]]},
		"react_front": {"length": 0.55, "keys": [
			[0.10, {"spine": [4, 0, 0], "neck": [14, 0, 0], "head": [16, 0, 0], "jaw": [-12, 0, 0], "fl_upper": [-10, 0, 0], "fr_upper": [-10, 0, 0], "ear_l": [0, 0, 12], "ear_r": [0, 0, -12]}],
			[0.28, {"spine": [2, 0, 0], "neck": [6, 0, 0], "head": [8, 0, 0], "jaw": [-4, 0, 0], "tail0": [-8, 0, 0]}]]},
		"react_left": {"length": 0.65, "keys": [
			[0.12, {"spine": [0, -10, -9], "chest": [0, -8, -8], "neck": [4, -14, 0], "head": [5, -14, 0], "fl_upper": [-12, 0, 0], "fr_upper": [10, 0, 0], "tail0": [0, 12, 0]}],
			[0.35, {"spine": [0, -4, -4], "neck": [2, -6, 0], "head": [2, -6, 0], "fr_lower": [15, 0, 0]}]]},
		"react_right": {"length": 0.65, "keys": [
			[0.12, {"spine": [0, 10, 9], "chest": [0, 8, 8], "neck": [4, 14, 0], "head": [5, 14, 0], "fr_upper": [-12, 0, 0], "fl_upper": [10, 0, 0], "tail0": [0, -12, 0]}],
			[0.35, {"spine": [0, 4, 4], "neck": [2, 6, 0], "head": [2, 6, 0], "fl_lower": [15, 0, 0]}]]},
		"react_stumble": {"length": 0.9, "keys": [
			[0.12, {"lift": 0.03, "spine": [-8, 0, 8], "neck": [8, -8, 0], "head": [12, -8, 0], "fl_upper": [-18, 0, 0], "fl_lower": [30, 0, 0], "fr_upper": [15, 0, 0], "hl_thigh": [18, 0, 0], "hr_thigh": [12, 0, 0]}],
			[0.36, {"lift": 0.03, "spine": [-5, 0, -5], "neck": [-8, 6, 0], "head": [-6, 6, 0], "fl_upper": [12, 0, 0], "fr_upper": [-14, 0, 0], "fr_lower": [25, 0, 0], "tail0": [0, -14, 0]}],
			[0.62, {"lift": -0.02, "spine": [3, 0, 0], "neck": [4, 0, 0], "fl_lower": [8, 0, 0], "fr_lower": [8, 0, 0]}]]},
		"leap_bite": {"length": 1.2, "keys": [
			[0.22, {"lift": -0.06, "spine": [-5, 0, 0], "neck": [5, 0, 0], "head": [4, 0, 0], "jaw": [-18, 0, 0], "fl_upper": [-12, 0, 0], "fl_lower": [20, 0, 0], "fr_upper": [-12, 0, 0], "fr_lower": [20, 0, 0], "hl_thigh": [25, 0, 0], "hl_shin": [-25, 0, 0], "hr_thigh": [25, 0, 0], "hr_shin": [-25, 0, 0], "tail0": [8, 0, 0]}],
			[0.4, {"lift": 0.08, "spine": [4, 0, 0], "neck": [-5, 0, 0], "head": [-3, 0, 0], "jaw": [-28, 0, 0], "fl_upper": [28, 0, 0], "fr_upper": [28, 0, 0], "hl_thigh": [-30, 0, 0], "hl_shin": [15, 0, 0], "hr_thigh": [-30, 0, 0], "hr_shin": [15, 0, 0], "tail0": [-8, 0, 0]}],
			[0.58, {"lift": 0.18, "spine": [-3, 0, 0], "neck": [-12, 0, 0], "neck2": [-6, 0, 0], "head": [-4, 0, 0], "jaw": [-30, 0, 0], "fl_upper": [40, 0, 0], "fl_lower": [-15, 0, 0], "fr_upper": [40, 0, 0], "fr_lower": [-15, 0, 0], "hl_thigh": [-24, 0, 0], "hr_thigh": [-24, 0, 0]}],
			[0.72, {"lift": 0.10, "spine": [-6, 0, 0], "neck": [-12, 0, 0], "head": [-3, 0, 0], "jaw": [-4, 0, 0], "fl_upper": [22, 0, 0], "fl_lower": [-25, 0, 0], "fr_upper": [22, 0, 0], "fr_lower": [-25, 0, 0], "hl_thigh": [-8, 0, 0], "hr_thigh": [-8, 0, 0]}],
			[0.88, {"lift": -0.04, "spine": [-5, 0, 0], "neck": [-6, 0, 0], "head": [3, 0, 0], "fl_upper": [-12, 0, 0], "fl_lower": [24, 0, 0], "fr_upper": [-12, 0, 0], "fr_lower": [24, 0, 0], "hl_thigh": [12, 0, 0], "hr_thigh": [12, 0, 0], "tail0": [4, 0, 0]}],
			[1.03, {"lift": -0.02, "spine": [2, 0, 0], "neck": [4, 0, 0], "head": [2, 0, 0], "fl_lower": [10, 0, 0], "fr_lower": [10, 0, 0]}]]},
		"bite_left": {"length": 0.8, "keys": [
			[0.2, {"spine": [3, -5, -4], "neck": [6, -14, 0], "head": [4, -18, 0], "jaw": [-24, 0, 0], "ear_l": [0, 0, 10], "ear_r": [0, 0, -10], "hl_thigh": [14, 0, 0], "hr_thigh": [10, 0, 0]}],
			[0.4, {"push": 0.08, "spine": [-4, 8, 5], "neck": [-12, 19, 0], "neck2": [-6, 12, 0], "head": [-5, 16, 0], "jaw": [-30, 0, 0], "fl_upper": [15, 0, 0], "fr_upper": [-8, 0, 0], "tail0": [0, -12, 0]}],
			[0.5, {"neck": [-8, 15, 0], "head": [-5, 10, 0], "jaw": [-3, 0, 0], "fl_lower": [-12, 0, 0], "tail0": [0, -8, 0]}],
			[0.65, {"spine": [2, 0, 0], "neck": [5, 3, 0], "head": [4, 2, 0], "jaw": [-5, 0, 0]}]]},
		"bite_right": {"length": 0.8, "keys": [
			[0.2, {"spine": [3, 5, 4], "neck": [6, 14, 0], "head": [4, 18, 0], "jaw": [-24, 0, 0], "ear_l": [0, 0, 10], "ear_r": [0, 0, -10], "hl_thigh": [10, 0, 0], "hr_thigh": [14, 0, 0]}],
			[0.4, {"push": 0.08, "spine": [-4, -8, -5], "neck": [-12, -19, 0], "neck2": [-6, -12, 0], "head": [-5, -16, 0], "jaw": [-30, 0, 0], "fl_upper": [-8, 0, 0], "fr_upper": [15, 0, 0], "tail0": [0, 12, 0]}],
			[0.5, {"neck": [-8, -15, 0], "head": [-5, -10, 0], "jaw": [-3, 0, 0], "fr_lower": [-12, 0, 0], "tail0": [0, 8, 0]}],
			[0.65, {"spine": [2, 0, 0], "neck": [5, -3, 0], "head": [4, -2, 0], "jaw": [-5, 0, 0]}]]},
		"running_bite": {"length": 0.75, "from": "run", "keys": [
			[0.16, {"spine": [4, 0, 0], "neck": [5, 0, 0], "head": [4, 0, 0], "jaw": [-22, 0, 0], "ear_l": [0, 0, 8], "ear_r": [0, 0, -8]}],
			[0.34, {"spine": [-6, 0, 0], "neck": [-16, 0, 0], "neck2": [-7, 0, 0], "head": [-6, 0, 0], "jaw": [-30, 0, 0], "tail0": [0, 8, 0]}],
			[0.44, {"neck": [-10, 0, 0], "head": [-4, 0, 0], "jaw": [-2, 0, 0]}],
			[0.6, {"neck": [4, 0, 0], "head": [4, 0, 0], "jaw": [-3, 0, 0]}]]}
	}
