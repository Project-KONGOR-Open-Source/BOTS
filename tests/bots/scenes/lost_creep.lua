-- Witch Slayer (Legion) At 0:42
-- What Happened Then:
--     2.2 seconds later, it loses the Legion melee creep, which was worth 62 gold to it, to Witch Slayer (Hellbourne). Its own shot was in the air already, and would have landed 0.40 seconds later.
--     3.2 seconds later, it loses the Legion melee creep, which was worth 62 gold to it, to the Hellbourne melee creep. It had not begun its swing yet, and its own hit would have landed 0.75 seconds later.
-- What It Had Decided Before:
--     At 0:39: It wants to deny the Legion melee creep with 176 health (worth 62 gold) in 1.6 seconds, before an enemy hero can. Other choices are the Legion melee creep with 137 health (worth 62 gold) and the Hellbourne ranged creep with 211 health (worth 86 gold). Before that, it had changed its mind 2 times within 1.6 seconds, at last taking one creep or another. [It has 473 of 473 health, and knows of Witch Slayer with 481 health 817 away and Predator with 571 health 460 away]
--     At 0:28: It takes the place that is best for it, which brings 4 gold. [It has 473 of 473 health, and knows of Witch Slayer with 511 health 1922 away and Predator with 587 health 1681 away]
--     At 0:00: It stays where the creeps are, because going home would cost it 23 gold more than the health is worth. [It has 454 of 454 health]

local object = getfenv(0).object

object.scene = {
    map = 'caldavar',
    time = 42050,
    team = 1,
    botLevel = 5,
    lane = 'bottom',
    hero = { name = 'Hero_WitchSlayer', level = 1, x = 13490, y = 1868, health = 473, maximum = 473 },
    heroNames = { Hero_WitchSlayer = 'Witch Slayer', Hero_Predator = 'Predator', Hero_Magmar = 'Magmus' },
    items = { { name = 'Item_HealthPotion', charges = 1 }, { name = 'Item_MinorTotem' }, { name = 'Item_RunesOfTheBlight', charges = 3 } },
    states = {  },
    decided = { health = 'stay', creep = 'take', target = 9, x = 13490, y = 1868 },
    units = {
        { name = 'Creep_HellbourneMelee', side = 'enemy', level = 1, x = 13784, y = 2311, health = 495, target = 10 },
        { name = 'Creep_HellbourneMelee', side = 'enemy', level = 1, x = 13795, y = 2343, health = 406, target = 9 },
        { name = 'Creep_HellbourneMelee', side = 'enemy', level = 1, x = 13749, y = 2410, health = 315, target = 9 },
        { name = 'Creep_HellbourneRanged', side = 'enemy', level = 1, x = 13886, y = 2347, health = 154, target = 11 },
        { name = 'Hero_WitchSlayer', side = 'enemy', level = 1, x = 13905, y = 2777, health = 484 },
        { name = 'Hero_Predator', side = 'enemy', level = 1, x = 14006, y = 2594, health = 538 },
        { name = 'Hero_Magmar', side = 'own', level = 1, x = 13558, y = 1798, health = 237 },
        { name = 'Building_LegionTower', side = 'own', level = 1, x = 13084, y = 1373, health = 1800 },
        { name = 'Creep_LegionMelee', side = 'own', level = 1, x = 13821, y = 2387, health = 139, target = 2 },
        { name = 'Creep_LegionMelee', side = 'own', level = 1, x = 13740, y = 2288, health = 159, target = 1 },
        { name = 'Creep_LegionMelee', side = 'own', level = 1, x = 13936, y = 2374, health = 278, target = 4 }
    }
}
