class_name GSMapWeaponStrip
extends GSMapEntity

## player_weaponstrip: Strip, StripWeaponsAndSuit, StripActiveWeapon and StripWeaponByClassName take the activator's weapons. The game owns inventories, so this
## sends a [code]strip[/code] event ([code]activator[/code], [code]suit[/code] for the second, and [code]only[/code]: "active" for
## StripActiveWeapon, the class for StripWeaponByClassName, else empty for all) and the game empties it.
