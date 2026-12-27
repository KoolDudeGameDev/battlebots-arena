-- Client-side hub: the latest server state and the actions modules call on each
-- other, so the client modules do not require one another in a circle.

local UserInputService = game:GetService("UserInputService")

local ClientState = {
	state = nil :: any, -- latest State push from the server
	aims = {} :: { [number]: number }, -- userId -> turret angle (others)
	localAim = 0,
	firing = false,
	autoFire = false, -- off at start (D86); E or the AUTO button turns it on
	isTouch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled,
	localSkillReadyAt = 0,
	camMode = "third", -- "third" (default) or "top" (D37)
	camYaw = 0, -- third-person facing, same angle convention as aim
	camPitch = nil :: number?, -- third-person camera elevation (radians); nil = Config.Camera.PitchDefault
	fireButtonHeld = false, -- mobile FIRE button (third-person)
	cursorFree = false, -- third-person on PC: Left Alt held, cursor unlocked
	menuOpen = false, -- the Garage is open: the mouse is free
	lockTarget = nil :: Model?, -- the robot your shots are locked onto (D83), from InputController
	actions = {} :: {
		pick: (index: number) -> (),
		useSkill: () -> (),
		toggleAuto: () -> (),
		toggleCam: () -> (),
		shake: (amount: number) -> (),
		garage: (open: boolean?) -> (),
		garageRefresh: () -> (),
		kick: (entityId: number) -> (), -- a shot left this robot's gun (recoil)
		gunShot: (entityId: number, x: number, z: number) -> Vector3?, -- where a shot of the main gun visibly leaves
		mountShot: (entityId: number, weapon: string, angle: number) -> Vector3?, -- a mount fired: its muzzle (D82)
	},
}

return ClientState
