# Robot Brawl

A top-down robot arena brawler: players drive robots, pick upgrade cards as they level
and fight each other and bosses across swapping maps.

## Language

### A robot's condition

**Condition**:
A robot's health-side state: health, armor, the front shield, active pods and burn,
and the rules for how hits, healing and burn change them.
_Avoid_: Health (too narrow), vitals, stats (stats are what the build allows)

**Hit**:
One instance of damage arriving at a robot, either direct or splash.
_Avoid_: Attack, damage event

**Direct hit**:
A hit from a single shot or strike aimed at the robot; it can be deflected by armor and
caught by the front shield.
_Avoid_: Normal hit

**Splash**:
A hit from an area: explosions, flames, burn. It is never deflected and passes the
front shield.
_Avoid_: AoE damage

**Armor**:
The robot's regenerating plating from Armor Plating cards; it takes hits before health.
_Avoid_: Shield

**Pod armor**:
Extra armor from an Armor Pod that goes first and runs out after a while.
_Avoid_: Bonus armor

**Front shield**:
The Shield Generator's recharging barrier that soaks direct hits from the front.
_Avoid_: Shield (Shield Pulse is a different thing)

**Shield Pulse**:
A skill that blocks every direct hit for a moment and halves splash.
_Avoid_: Shield, bubble

**Burn**:
Damage over time after being set alight by flames, a boss or lava, credited to whoever
set it.
_Avoid_: Fire damage, DoT

### Weapons

**Main weapon**:
The weapon a robot is built around and fires with the trigger (blaster, rockets, flamethrower, saw, net gun, the Bomber core's scrap cannon).
_Avoid_: Primary, gun

**Mount**:
An extra weapon from an upgrade card, fixed on the hull, that works on its own: guns pick a target in front, the Mortar, Fire Bomb and Spike Traps are lobbed at one, the Harpoon drags one in, melee mounts hit what they touch, and the Shield Generator only guards.
_Avoid_: Attachment, turret, secondary

### What players see

**Body**:
The robot as drawn: hull, turret, wheels and weapons. Each client builds it; it never collides.
_Avoid_: Model, skin (nothing about it is cosmetic choice yet)

**Look**:
The short text the server writes that says which body to build: robot, level band, weapons and ranks.
_Avoid_: Build (that is the cards a player picked)

**Cover**:
A piece of the map that stops robots and shots. The server keeps its shape, each client draws its art.
_Avoid_: Obstacle, prop

**Overhead**:
A drawn part above the play field, such as a tree crown or an arch, that the camera sees through.
_Avoid_: Canopy (only tree crowns)

### Who is in the arena

**Player**:
A person in the server, driving their own robot from their client.
_Avoid_: User, human (fine in talk, but code says player)

**Bot**:
A robot the server drives to fill a quiet server up to 8 robots (D96). It plays by the player rules (levels, cards, weapons, XP) but never earns coins, is never saved, and carries "[BOT]" in its name.
_Avoid_: NPC, AI, dummy (a dummy is a debug target that never moves or shoots)

**Dummy**:
A debug target robot from `/dummy` that stands still and never shoots back.
_Avoid_: Bot, NPC
