-- Glacius (Legion) At 5:11
-- What Happened Then:
--     2.5 seconds later, it loses the Legion melee creep, which was worth 62 gold to it, to Glacius (Hellbourne). Its own shot was in the air already, and would have landed 0.25 seconds later.
--     8.0 seconds later, it loses the Legion ranged creep, which was worth 41 gold to it, to Glacius (Hellbourne). It had given this one up, but this log does not tell why.
-- What It Had Decided:
--     At 5:10: It wants to deny the Legion melee creep with 160 health (worth 62 gold) in 3.2 seconds. An enemy hero could take it at about the same time, in 3.2 seconds. It leaves out the Hellbourne melee creep with 88 health (worth 107 gold) and the Hellbourne ranged creep with 300 health (worth 86 gold). [It has 625 of 625 health, and knows of Glacius (Hellbourne) with 584 health 956 units away]
--     At 4:07: It keeps the place where it is or is going already, which brings 97 gold. [It has 616 of 625 health, and knows of Glacius (Hellbourne) with 587 health 1208 units away]
--     At 4:03: It has nearly all of its health, and thinks neither of an item nor of the way home. [It has 612 of 625 health, and knows of Glacius (Hellbourne) with 587 health 1206 units away]

local object = getfenv(0).object

object.scene = {
    map = 'caldavar',
    time = 311050,
    team = 1,
    botLevel = 5,
    lane = 'middle',
    meeting = { x = 7753, y = 7429 },
    hero = { name = 'Hero_Frosty', level = 5, x = 7381, y = 6782, health = 625, maximum = 625 },
    heroNames = { Hero_Frosty = 'Glacius' },
    items = { { name = 'Item_MinorTotem' }, { name = 'Item_RunesOfTheBlight', charges = 3 } },
    states = {  },
    decided = { health = 'healthy', creep = 'take', target = 1, x = 7381, y = 6782 },
    units = {
        { name = 'Creep_LegionMelee', side = 'own', level = 1, x = 7655, y = 7218, health = 129 },
        { name = 'Creep_LegionRanged', side = 'own', level = 1, x = 7275, y = 7111, health = 300 },
        { name = 'Hero_Frosty', side = 'enemy', level = 4, x = 8010, y = 7502, health = 585 },
        { name = 'Creep_HellbourneRanged', side = 'enemy', level = 1, x = 8023, y = 7422, health = 300, target = 1 },
        { name = 'Building_LegionTower', side = 'own', level = 1, x = 6592, y = 6304, health = 1614 }
    }
}
